import { describe, expect, it } from 'vitest';
import {
  CREATE_IF_ABSENT_CONDITION,
  farmPartitionKey,
  taskSortKey,
} from '../src/adapters/dynamodb/task-recurrence.js';
import {
  IDEMPOTENCY_ACTION_SUBMIT_REPORT,
  createDynamoDbTaskReportsRepository,
  idempotencyPartitionKey,
  idempotencySortKey,
  reportSortKey,
  type DynamoDbGetItemInput,
  type DynamoDbGetItemOutput,
  type DynamoDbTaskReportsClient,
  type DynamoDbTransactWriteItemsInput,
} from '../src/adapters/dynamodb/task-reports.js';
import { TaskSchema, type Task } from '../src/modules/tasks/model.js';
import {
  buildPhotoStorageKey,
  computeReportPayloadFingerprint,
  deterministicReportId,
  type SubmitTaskReportCommand,
} from '../src/modules/tasks/report-model.js';
import { AppError } from '../src/shared/errors.js';
import { EMPLOYEE_CE, EMPLOYEE_HT, FARM_HT, FIXED_NOW, MANAGER_HT_CE, ORG_A } from './helpers.js';

// Toutes les données de ce fichier sont entièrement fictives.
// Note : les tests ci-dessous utilisent une simulation locale en mémoire du client DynamoDB
// (reproduisant GetItem et TransactWriteItems atomique avec rollback), et non AWS réel.

const TASKS_TABLE = 'fianakams-test-Tasks';
const IDEMP_TABLE = 'fianakams-test-Idempotency';
const TASK_ID = '00000000-0000-4000-8000-000000000801';
const PHOTO_ID = '00000000-0000-4000-8000-000000009101';

function createTransactionCanceledError(): Error {
  const err = new Error('Transaction cancelled');
  err.name = 'TransactionCanceledException';
  return err;
}

function createSimulatedDynamoDbTables() {
  const tables = new Map<string, Map<string, Record<string, unknown>>>([
    [TASKS_TABLE, new Map()],
    [IDEMP_TABLE, new Map()],
  ]);
  let beforeTransact: (() => Promise<void>) | undefined;

  const keyOf = (pk: unknown, sk: unknown) => `${String(pk)}\u0000${String(sk)}`;

  function table(name: string): Map<string, Record<string, unknown>> {
    const t = tables.get(name);
    if (!t) throw new Error(`Table inconnue : ${name}`);
    return t;
  }

  function seedTask(task: Task): void {
    const validated = TaskSchema.parse(task);
    const pk = farmPartitionKey(validated.organizationId, validated.farmId);
    const sk = taskSortKey(validated.id);
    table(TASKS_TABLE).set(keyOf(pk, sk), structuredClone({ pk, sk, entityType: 'TASK', ...validated }));
  }

  function deleteIdempotencyTtl(organizationId: string, userId: string, idempotencyKey: string): void {
    const pk = idempotencyPartitionKey(organizationId, userId);
    const sk = idempotencySortKey(IDEMPOTENCY_ACTION_SUBMIT_REPORT, idempotencyKey);
    table(IDEMP_TABLE).delete(keyOf(pk, sk));
  }

  const client: DynamoDbTaskReportsClient = {
    async getItem(input: DynamoDbGetItemInput): Promise<DynamoDbGetItemOutput> {
      const item = table(input.TableName).get(keyOf(input.Key.pk, input.Key.sk));
      return item ? { Item: structuredClone(item) } : {};
    },

    async transactWriteItems(input: DynamoDbTransactWriteItemsInput): Promise<void> {
      if (beforeTransact) {
        const hook = beforeTransact;
        beforeTransact = undefined;
        await hook();
      }
      // Vérifie toutes les conditions avant d'appliquer (atomicité tout-ou-rien).
      const pendingWrites: Array<() => void> = [];
      for (const op of input.TransactItems) {
        if ('Put' in op) {
          const t = table(op.Put.TableName);
          const k = keyOf(op.Put.Item.pk, op.Put.Item.sk);
          if (op.Put.ConditionExpression === CREATE_IF_ABSENT_CONDITION && t.has(k)) {
            throw createTransactionCanceledError();
          }
          pendingWrites.push(() => t.set(k, structuredClone(op.Put.Item)));
        } else {
          const t = table(op.Update.TableName);
          const k = keyOf(op.Update.Key.pk, op.Update.Key.sk);
          const existing = t.get(k);
          const values = op.Update.ExpressionAttributeValues ?? {};
          const photoUpdateMatch = /^SET photos\[(\d+)\]\.#status = :ready$/.exec(op.Update.UpdateExpression);
          if (photoUpdateMatch) {
            const index = Number(photoUpdateMatch[1]);
            const photos = Array.isArray(existing?.photos)
              ? (existing.photos as Array<Record<string, unknown>>)
              : null;
            const slot = photos?.[index];
            if (
              !existing ||
              existing.validationStatus !== values[':submitted'] ||
              !photos ||
              !slot ||
              slot.id !== values[':photoId'] ||
              slot.status !== values[':pending']
            ) {
              throw createTransactionCanceledError();
            }
            pendingWrites.push(() => {
              const nextPhotos = photos.map((item, i) =>
                i === index ? { ...item, status: values[':ready'] } : item,
              );
              t.set(k, { ...existing, photos: nextPhotos });
            });
          } else if (
            op.Update.UpdateExpression ===
            'SET validationStatus = :decision, reviewedByUserId = :reviewer, reviewedAt = :reviewedAt, reviewNote = :reviewNote'
          ) {
            const photos = Array.isArray(existing?.photos)
              ? (existing.photos as Array<Record<string, unknown>>)
              : [];
            const photoCountExpected = values[':photoCount'];
            const readyExpected = values[':ready'];
            const expectedRev = values[':expectedRevision'];
            const currentRev = existing?.revision === undefined ? 1 : existing.revision;
            if (
              !existing ||
              existing.validationStatus !== values[':submitted'] ||
              (expectedRev !== undefined && currentRev !== expectedRev) ||
              (photoCountExpected !== undefined && photos.length !== photoCountExpected) ||
              (readyExpected !== undefined && photos.some((p) => p.status !== readyExpected))
            ) {
              throw createTransactionCanceledError();
            }
            pendingWrites.push(() =>
              t.set(k, {
                ...existing,
                validationStatus: values[':decision'],
                reviewedByUserId: values[':reviewer'],
                reviewedAt: values[':reviewedAt'],
                reviewNote: values[':reviewNote'],
              }),
            );
          } else if (op.Update.UpdateExpression.startsWith('SET id = :id, revision = :nextRevision,')) {
            const expectedPrevRev = values[':expectedPrevRev'];
            const currentRev = existing?.revision === undefined ? 1 : existing.revision;
            if (
              !existing ||
              existing.validationStatus !== values[':rejected'] ||
              currentRev !== expectedPrevRev
            ) {
              throw createTransactionCanceledError();
            }
            pendingWrites.push(() =>
              t.set(k, {
                ...existing,
                id: values[':id'],
                revision: values[':nextRevision'],
                authorUserId: values[':authorUserId'],
                comment: values[':comment'],
                quantityNote: values[':quantityNote'],
                photos: structuredClone(values[':photos']),
                validationStatus: values[':submitted'],
                submittedAt: values[':submittedAt'],
                reviewedByUserId: values[':nullVal'],
                reviewedAt: values[':nullVal'],
                reviewNote: values[':nullVal'],
                previousRevisions: structuredClone(values[':previousRevisions']),
              }),
            );
          } else if (op.Update.UpdateExpression === 'SET #status = :nextTaskStatus') {
            if (!existing || existing.status !== values[':submitted']) {
              throw createTransactionCanceledError();
            }
            pendingWrites.push(() => t.set(k, { ...existing, status: values[':nextTaskStatus'] }));
          } else {
            if (
              !existing ||
              existing.assigneeUserId !== values[':userId'] ||
              (existing.status !== values[':todo'] && existing.status !== values[':inProgress'])
            ) {
              throw createTransactionCanceledError();
            }
            pendingWrites.push(() => t.set(k, { ...existing, status: values[':submitted'] }));
          }
        }
      }
      for (const write of pendingWrites) write();
    },
  };

  return {
    client,
    seedTask,
    deleteIdempotencyTtl,
    setBeforeTransact: (fn: () => Promise<void>) => {
      beforeTransact = fn;
    },
    tasksTable: () => table(TASKS_TABLE),
    idempTable: () => table(IDEMP_TABLE),
  };
}

function makeCommand(overrides: Partial<SubmitTaskReportCommand> = {}): SubmitTaskReportCommand {
  const input = {
    comment: 'Collecte terminée sur site.',
    quantityNote: '36 œufs',
    photos: [
      {
        id: PHOTO_ID,
        fileName: 'photo-fictive-1.png',
        mimeType: 'image/png' as const,
        sizeBytes: 68,
      },
    ],
  };
  const organizationId = overrides.organizationId ?? ORG_A;
  const farmId = overrides.farmId ?? FARM_HT;
  const taskId = overrides.taskId ?? TASK_ID;
  const userId = overrides.userId ?? EMPLOYEE_HT;
  return {
    organizationId,
    farmId,
    taskId,
    userId,
    idempotencyKey: 'dynamo-key-1',
    payloadFingerprint: computeReportPayloadFingerprint(organizationId, farmId, taskId, input),
    previousRevision: null,
    report: {
      id: deterministicReportId(organizationId, farmId, taskId),
      revision: 1,
      organizationId,
      farmId,
      taskId,
      authorUserId: userId,
      comment: input.comment,
      quantityNote: input.quantityNote,
      photos: [
        {
          id: PHOTO_ID,
          storageKey: buildPhotoStorageKey(organizationId, farmId, taskId, PHOTO_ID),
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: 68,
          status: 'pending_upload',
        },
      ],
      validationStatus: 'submitted',
      submittedAt: FIXED_NOW.toISOString(),
      reviewedByUserId: null,
      reviewedAt: null,
      reviewNote: null,
      previousRevisions: [],
    },
    expiresAtEpochSeconds: Math.floor(FIXED_NOW.getTime() / 1000) + 86400,
    ...overrides,
  };
}

describe('adaptateur DynamoDB durable : comptes rendus et idempotence atomique', () => {
  it('écrit atomiquement rapport, clé d’idempotence et statut submitted, puis rejoue sans doublon', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const cmd = makeCommand();
    const first = await repo.submitReport(cmd);
    expect(first.kind).toBe('created');

    // Vérifie la persistance dans les deux tables avec partitionnement strict.
    const pk = farmPartitionKey(ORG_A, FARM_HT);
    expect(sim.tasksTable().get(`${pk}\u0000${reportSortKey(TASK_ID)}`)).toBeDefined();
    expect(sim.tasksTable().get(`${pk}\u0000${taskSortKey(TASK_ID)}`)?.status).toBe('submitted');
    expect(sim.idempTable().size).toBe(1);

    // Relecture durable.
    const stored = await repo.findReportByTask(ORG_A, FARM_HT, TASK_ID);
    expect(stored).toEqual(first.report);

    // Nouvelle tentative identique : rejouée sans erreur ni doublon.
    const replay = await repo.submitReport(cmd);
    expect(replay.kind).toBe('replayed');
    expect(replay.report).toEqual(first.report);
    expect(sim.idempTable().size).toBe(1);

    // Même clé d'idempotence avec autre empreinte : 409 CONFLICT.
    await expect(
      repo.submitReport({ ...cmd, payloadFingerprint: 'empreinte-differente' }),
    ).rejects.toMatchObject({
      code: 'CONFLICT',
      status: 409,
    });

    // Même après expiration TTL de la table Idempotency, la clé durable REPORT# + statut bloquent tout doublon.
    sim.deleteIdempotencyTtl(ORG_A, EMPLOYEE_HT, cmd.idempotencyKey);
    await expect(
      repo.submitReport({ ...cmd, idempotencyKey: 'nouvelle-cle-apres-ttl' }),
    ).rejects.toMatchObject({
      code: 'CONFLICT',
      status: 409,
    });
  });

  it('résout une course concurrente (TransactionCanceledException) en replay idempotent sans doublon', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'in_progress',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const cmd = makeCommand();
    // Simule un appel concurrent qui valide la transaction juste avant notre propre transactWriteItems.
    sim.setBeforeTransact(async () => {
      const winner = await repo.submitReport(cmd);
      expect(winner.kind).toBe('created');
    });

    const second = await repo.submitReport(cmd);
    expect(second.kind).toBe('replayed');
    expect(second.report).toEqual(cmd.report);
  });

  it('refait une lecture forte d’idempotence si un rapport apparaît après une première relecture d’idempotence vide', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const cmd = makeCommand({ idempotencyKey: 'course-fenetre-entre-lectures' });
    let idempGets = 0;
    let consistentIdempGets = 0;
    let raceCommitted = false;

    const winnerRepo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const racingClient: DynamoDbTaskReportsClient = {
      async getItem(input) {
        if (input.TableName === IDEMP_TABLE) {
          idempGets += 1;
          if (input.ConsistentRead) consistentIdempGets += 1;
          // 1re lecture (avant transaction) : vide.
          // 2e lecture (1re relecture après TransactionCanceledException) : encore vide avant le commit gagnant.
          if (idempGets === 2 && !raceCommitted) {
            raceCommitted = true;
            // Le gagnant committe atomiquement juste entre la 1re relecture d'idempotence et la lecture REPORT#.
            const result = await sim.client.getItem(input);
            await winnerRepo.submitReport(cmd);
            return result;
          }
        }
        return sim.client.getItem(input);
      },
      async transactWriteItems() {
        throw createTransactionCanceledError();
      },
    };

    const repo = createDynamoDbTaskReportsRepository({
      client: racingClient,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const result = await repo.submitReport(cmd);
    expect(result.kind).toBe('replayed');
    expect(result.report).toEqual(cmd.report);
    // 1 avant transaction + 1 après annulation (vide) + 1 seconde lecture forte après constat du rapport.
    expect(idempGets).toBe(3);
    expect(consistentIdempGets).toBe(3);
  });

  it('propage une TransactionCanceledException transitoire (course/throttling sans conflit confirmé) au lieu de renvoyer 409', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const transientCancel = Object.assign(new Error('TransactionConflict'), {
      name: 'TransactionCanceledException',
      CancellationReasons: [{ Code: 'TransactionConflict' }],
    });
    sim.setBeforeTransact(async () => {
      throw transientCancel;
    });

    const cmd = makeCommand();
    // L'erreur opérationnelle transitoire est propagée telle quelle (pas un AppError 409).
    await expect(repo.submitReport(cmd)).rejects.toBe(transientCancel);
    expect(sim.idempTable().size).toBe(0);

    // Une nouvelle tentative avec la même clé réussit et crée l'unique rapport.
    const retry = await repo.submitReport(cmd);
    expect(retry.kind).toBe('created');
    expect(retry.report).toEqual(cmd.report);
  });

  it('classe une TransactionCanceledException selon la cause confirmée en relecture (409 conflit, 422 close, 403 réassignée)', async () => {
    // Cas A : un autre appel concurrent a déjà soumis sous une autre clé -> 409 CONFLICT confirmé.
    const simConflict = createSimulatedDynamoDbTables();
    simConflict.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });
    const repoConflict = createDynamoDbTaskReportsRepository({
      client: simConflict.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });
    simConflict.setBeforeTransact(async () => {
      await repoConflict.submitReport(makeCommand({ idempotencyKey: 'autre-cle-concurrente' }));
    });
    await expect(repoConflict.submitReport(makeCommand({ idempotencyKey: 'ma-cle' }))).rejects.toMatchObject({
      code: 'CONFLICT',
      status: 409,
    });

    // Cas B : la tâche a été clôturée (done) concurremment -> 422 BUSINESS_RULE_VIOLATION.
    const simClosed = createSimulatedDynamoDbTables();
    simClosed.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });
    const repoClosed = createDynamoDbTaskReportsRepository({
      client: simClosed.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });
    simClosed.setBeforeTransact(async () => {
      simClosed.seedTask({
        id: TASK_ID,
        organizationId: ORG_A,
        farmId: FARM_HT,
        activity: 'poultry',
        title: 'Ramasser les œufs',
        assigneeUserId: EMPLOYEE_HT,
        localDate: '2026-11-02',
        priority: 'normal',
        status: 'done',
      });
    });
    await expect(repoClosed.submitReport(makeCommand())).rejects.toMatchObject({
      code: 'BUSINESS_RULE_VIOLATION',
      status: 422,
    });

    // Cas C : la tâche a été réassignée concurremment -> 403 FORBIDDEN.
    const simReassigned = createSimulatedDynamoDbTables();
    simReassigned.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });
    const repoReassigned = createDynamoDbTaskReportsRepository({
      client: simReassigned.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });
    simReassigned.setBeforeTransact(async () => {
      simReassigned.seedTask({
        id: TASK_ID,
        organizationId: ORG_A,
        farmId: FARM_HT,
        activity: 'poultry',
        title: 'Ramasser les œufs',
        assigneeUserId: MANAGER_HT_CE,
        localDate: '2026-11-02',
        priority: 'normal',
        status: 'todo',
      });
    });
    await expect(repoReassigned.submitReport(makeCommand())).rejects.toMatchObject({
      code: 'FORBIDDEN',
      status: 403,
    });
  });

  it('refuse le replay (403) si la tâche a été réassignée après la soumission initiale', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const cmd = makeCommand();
    expect((await repo.submitReport(cmd)).kind).toBe('created');

    // Réassignation de la tâche à un autre membre de la ferme.
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: MANAGER_HT_CE,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'submitted',
    });

    // L'ancien assigné ne peut plus obtenir de replay sur cette tâche.
    await expect(repo.submitReport(cmd)).rejects.toMatchObject({
      code: 'FORBIDDEN',
      status: 403,
    });
  });

  it('refuse une personne non assignée (403) et une tâche absente de la ferme (404)', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    await expect(repo.submitReport(makeCommand({ userId: MANAGER_HT_CE }))).rejects.toBeInstanceOf(AppError);
    await expect(repo.submitReport(makeCommand({ userId: MANAGER_HT_CE }))).rejects.toMatchObject({
      code: 'FORBIDDEN',
      status: 403,
    });

    await expect(
      repo.submitReport(
        makeCommand({
          userId: EMPLOYEE_CE,
          farmId: '00000000-0000-4000-8000-000000001002',
        }),
      ),
    ).rejects.toMatchObject({
      code: 'NOT_FOUND',
      status: 404,
    });
  });

  it('confirme une photo de manière atomique et idempotente sans écraser les autres photos ni autoriser un tiers', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const photoId2 = '00000000-0000-4000-8000-000000009102';
    const baseCmd = makeCommand();
    const multiPhotoCmd: SubmitTaskReportCommand = {
      ...baseCmd,
      report: {
        ...baseCmd.report,
        photos: [
          ...baseCmd.report.photos,
          {
            id: photoId2,
            storageKey: buildPhotoStorageKey(ORG_A, FARM_HT, TASK_ID, photoId2),
            fileName: 'photo-fictive-2.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: 120,
            status: 'pending_upload',
          },
        ],
      },
    };
    await repo.submitReport(multiPhotoCmd);

    // Un non-assigné ne peut pas confirmer.
    await expect(
      repo.confirmPhotoUpload({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        photoId: PHOTO_ID,
        userId: MANAGER_HT_CE,
      }),
    ).rejects.toMatchObject({ code: 'FORBIDDEN', status: 403 });

    // Confirmation de la 1re photo : seule la 1re passe à ready.
    const confirmed1 = await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: PHOTO_ID,
      userId: EMPLOYEE_HT,
    });
    expect(confirmed1.status).toBe('ready');

    // Reprise idempotente sur la 1re photo déjà ready.
    const replay1 = await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: PHOTO_ID,
      userId: EMPLOYEE_HT,
    });
    expect(replay1).toEqual(confirmed1);

    // Course concurrente sur la 2e photo : un autre appel confirme juste avant transactWriteItems.
    sim.setBeforeTransact(async () => {
      await repo.confirmPhotoUpload({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        photoId: photoId2,
        userId: EMPLOYEE_HT,
      });
    });
    const confirmed2 = await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: photoId2,
      userId: EMPLOYEE_HT,
    });
    expect(confirmed2.status).toBe('ready');

    const stored = await repo.findReportByTask(ORG_A, FARM_HT, TASK_ID);
    expect(stored?.photos.map((p) => [p.id, p.status])).toEqual([
      [PHOTO_ID, 'ready'],
      [photoId2, 'ready'],
    ]);
  });

  it('reviewReport refuse la validation si une photo est encore en attente, puis valide atomiquement et bloque les conflits', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'todo',
    });
    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    await repo.submitReport(makeCommand());

    // 1. Photo encore pending_upload -> 422 BUSINESS_RULE_VIOLATION.
    await expect(
      repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: MANAGER_HT_CE,
        decision: 'validated',
        reviewNote: null,
        reviewedAt: FIXED_NOW.toISOString(),
        expectedRevision: 1,
      }),
    ).rejects.toMatchObject({ status: 422, code: 'BUSINESS_RULE_VIOLATION' });

    // 2. Confirme la photo puis valide atomiquement (rapport + tâche).
    await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: PHOTO_ID,
      userId: EMPLOYEE_HT,
    });

    const reviewed = await repo.reviewReport({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      reviewerUserId: MANAGER_HT_CE,
      decision: 'validated',
      reviewNote: 'Conforme.',
      reviewedAt: FIXED_NOW.toISOString(),
      expectedRevision: 1,
    });
    expect(reviewed.validationStatus).toBe('validated');
    expect(reviewed.reviewedByUserId).toBe(MANAGER_HT_CE);
    expect(reviewed.reviewNote).toBe('Conforme.');

    const storedTask = await sim.client.getItem({
      TableName: TASKS_TABLE,
      Key: { pk: farmPartitionKey(ORG_A, FARM_HT), sk: taskSortKey(TASK_ID) },
    });
    expect(storedTask.Item?.status).toBe('done');

    // 3. Décision concurrente/répétée -> 409 CONFLICT.
    await expect(
      repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: '00000000-0000-4000-8000-000000000001',
        decision: 'rejected',
        reviewNote: 'Conflit attendu.',
        reviewedAt: FIXED_NOW.toISOString(),
        expectedRevision: 1,
      }),
    ).rejects.toMatchObject({ status: 409, code: 'CONFLICT' });
  });

  it('rétrocompatibilité : relit une ancienne ligne REPORT# sans champs de décision et les normalise à null', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'submitted',
    });

    const pk = farmPartitionKey(ORG_A, FARM_HT);
    const sk = reportSortKey(TASK_ID);
    // Ancienne ligne pré-PR28 : aucun des champs reviewedByUserId / reviewedAt / reviewNote n'est présent.
    sim.tasksTable().set(`${pk}\u0000${sk}`, {
      pk,
      sk,
      entityType: 'TASK_REPORT',
      id: deterministicReportId(ORG_A, FARM_HT, TASK_ID),
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      authorUserId: EMPLOYEE_HT,
      comment: 'Ancien rapport enregistré avant la PR validation.',
      quantityNote: '36 œufs',
      photos: [
        {
          id: PHOTO_ID,
          storageKey: buildPhotoStorageKey(ORG_A, FARM_HT, TASK_ID, PHOTO_ID),
          fileName: 'photo-ancienne.png',
          mimeType: 'image/png',
          sizeBytes: 68,
          status: 'ready',
        },
      ],
      validationStatus: 'submitted',
      submittedAt: FIXED_NOW.toISOString(),
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const loaded = await repo.findReportByTask(ORG_A, FARM_HT, TASK_ID);
    expect(loaded).not.toBeNull();
    expect(loaded?.reviewedByUserId).toBeNull();
    expect(loaded?.reviewedAt).toBeNull();
    expect(loaded?.reviewNote).toBeNull();

    // Une décision du responsable fonctionne ensuite normalement sur cette ancienne ligne.
    const validated = await repo.reviewReport({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      reviewerUserId: MANAGER_HT_CE,
      decision: 'validated',
      reviewNote: 'Validation sur ancien format.',
      reviewedAt: FIXED_NOW.toISOString(),
      expectedRevision: 1,
    });
    expect(validated.validationStatus).toBe('validated');
    expect(validated.reviewedByUserId).toBe(MANAGER_HT_CE);
  });

  it('rétrocompatibilité : relit un ancien receipt d’idempotence sans champs de décision et les normalise à null', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'submitted',
    });

    const cmd = makeCommand();
    const idempPk = idempotencyPartitionKey(ORG_A, EMPLOYEE_HT);
    const idempSk = idempotencySortKey(IDEMPOTENCY_ACTION_SUBMIT_REPORT, cmd.idempotencyKey);

    // Ancien receipt d'idempotence pré-PR28 : `report` ne contient pas reviewedByUserId / reviewedAt / reviewNote.
    const legacyReport: Record<string, unknown> = { ...cmd.report };
    delete legacyReport.reviewedByUserId;
    delete legacyReport.reviewedAt;
    delete legacyReport.reviewNote;
    sim.idempTable().set(`${idempPk}\u0000${idempSk}`, {
      pk: idempPk,
      sk: idempSk,
      entityType: 'IDEMPOTENCY',
      payloadFingerprint: cmd.payloadFingerprint,
      report: legacyReport,
      expiresAt: cmd.expiresAtEpochSeconds,
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    const replayed = await repo.submitReport(cmd);
    expect(replayed.kind).toBe('replayed');
    expect(replayed.report.reviewedByUserId).toBeNull();
    expect(replayed.report.reviewedAt).toBeNull();
    expect(replayed.report.reviewNote).toBeNull();
    expect(replayed.report.revision).toBe(1);
    expect(replayed.report.previousRevisions).toEqual([]);
  });

  it('resoumission versionnée DynamoDB : rejet -> renvoi rev 2 atomique (historique immuable) -> rejeu idempotent -> concurrence -> validation ciblée', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'in_progress',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    // 1. Soumission rev 1 + confirmation photo + rejet motivé.
    await repo.submitReport(makeCommand());
    await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: PHOTO_ID,
      userId: EMPLOYEE_HT,
    });
    const rejected = await repo.reviewReport({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      reviewerUserId: MANAGER_HT_CE,
      decision: 'rejected',
      reviewNote: 'Photo floue, reprendre la saisie.',
      reviewedAt: '2026-11-02T10:00:00.000Z',
      expectedRevision: 1,
    });
    expect(rejected.validationStatus).toBe('rejected');

    // 2. Concurrence de deux renvois différents sur rev 1 : un seul crée rev 2, l'autre obtient 409.
    const photoRev2Id = '00000000-0000-4000-8000-000000009992';
    const rev2Input = {
      comment: 'Collecte recomptée et photo nette.',
      quantityNote: '42 œufs',
      previousRevision: 1,
      photos: [
        {
          id: photoRev2Id,
          fileName: 'photo-rev2.png',
          mimeType: 'image/png' as const,
          sizeBytes: 68,
        },
      ],
    };
    const rev2CmdA: SubmitTaskReportCommand = {
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      userId: EMPLOYEE_HT,
      idempotencyKey: 'dynamo-rev2-a',
      payloadFingerprint: computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, rev2Input),
      previousRevision: 1,
      report: {
        id: deterministicReportId(ORG_A, FARM_HT, TASK_ID, 2),
        revision: 2,
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        authorUserId: EMPLOYEE_HT,
        comment: rev2Input.comment,
        quantityNote: rev2Input.quantityNote,
        photos: [
          {
            id: photoRev2Id,
            storageKey: buildPhotoStorageKey(ORG_A, FARM_HT, TASK_ID, photoRev2Id, 2),
            fileName: 'photo-rev2.png',
            mimeType: 'image/png',
            sizeBytes: 68,
            status: 'pending_upload',
          },
        ],
        validationStatus: 'submitted',
        submittedAt: '2026-11-02T11:00:00.000Z',
        reviewedByUserId: null,
        reviewedAt: null,
        reviewNote: null,
        previousRevisions: [],
      },
      expiresAtEpochSeconds: Math.floor(FIXED_NOW.getTime() / 1000) + 86400,
    };
    const rev2CmdB: SubmitTaskReportCommand = {
      ...rev2CmdA,
      idempotencyKey: 'dynamo-rev2-b',
    };

    // Simuler une course : pendant la transaction de B, A passe en premier.
    sim.setBeforeTransact(async () => {
      await repo.submitReport(rev2CmdA);
    });
    await expect(repo.submitReport(rev2CmdB)).rejects.toMatchObject({ status: 409, code: 'CONFLICT' });

    // Rejeu idempotent de A -> replayed sans créer rev 3.
    const replayed = await repo.submitReport(rev2CmdA);
    expect(replayed.kind).toBe('replayed');
    expect(replayed.report.revision).toBe(2);
    expect(replayed.report.previousRevisions).toHaveLength(1);
    expect(replayed.report.previousRevisions[0]?.reviewNote).toBe('Photo floue, reprendre la saisie.');
    expect(replayed.report.previousRevisions[0]?.photos[0]?.id).toBe(PHOTO_ID);

    // 3. Confirmation photo rev 2 puis validation : expectedRevision=1 échoue en 409, expectedRevision=2 réussit.
    await repo.confirmPhotoUpload({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      photoId: photoRev2Id,
      userId: EMPLOYEE_HT,
    });
    await expect(
      repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: MANAGER_HT_CE,
        decision: 'validated',
        reviewNote: 'Obsolète',
        reviewedAt: '2026-11-02T12:00:00.000Z',
        expectedRevision: 1,
      }),
    ).rejects.toMatchObject({ status: 409, code: 'CONFLICT' });

    const validated = await repo.reviewReport({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      reviewerUserId: MANAGER_HT_CE,
      decision: 'validated',
      reviewNote: 'Validé rev 2.',
      reviewedAt: '2026-11-02T12:05:00.000Z',
      expectedRevision: 2,
    });
    expect(validated.revision).toBe(2);
    expect(validated.validationStatus).toBe('validated');
    expect(validated.previousRevisions).toHaveLength(1);
  });

  it('rétrocompatibilité fingerprint v1 : previousRevision omis ou null produit exactement le hash legacy d’un ancien reçu', async () => {
    const legacyCanonical = JSON.stringify({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      comment: 'Collecte terminée sur site.',
      quantityNote: '36 œufs',
      photos: [
        {
          id: PHOTO_ID,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
      ],
    });
    const { createHash } = await import('node:crypto');
    const expectedLegacyHash = createHash('sha256').update(legacyCanonical).digest('hex');

    const inputOmitted = {
      comment: 'Collecte terminée sur site.',
      quantityNote: '36 œufs',
      photos: [
        {
          id: PHOTO_ID,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png' as const,
          sizeBytes: 68,
        },
      ],
    };
    const fpOmitted = computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, inputOmitted);
    const fpNull = computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, {
      ...inputOmitted,
      previousRevision: null,
    });
    expect(fpOmitted).toBe(expectedLegacyHash);
    expect(fpNull).toBe(expectedLegacyHash);
  });

  it('CAS concurrent DynamoDB : décision visant rev 1 échoue en 409 si rev 2 est soumise pendant la transaction, et limite de 10 révisions appliquée', async () => {
    const sim = createSimulatedDynamoDbTables();
    sim.seedTask({
      id: TASK_ID,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'poultry',
      title: 'Ramasser les œufs',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-11-02',
      priority: 'normal',
      status: 'in_progress',
    });

    const repo = createDynamoDbTaskReportsRepository({
      client: sim.client,
      tasksTableName: TASKS_TABLE,
      idempotencyTableName: IDEMP_TABLE,
    });

    // Soumission rev 1 sans photo -> prête à être examinée.
    const rev1Cmd = makeCommand({
      idempotencyKey: 'cas-rev1',
      payloadFingerprint: computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, {
        comment: 'Rev 1',
        photos: [],
      }),
      report: {
        ...makeCommand().report,
        comment: 'Rev 1',
        quantityNote: null,
        photos: [],
      },
    });
    await repo.submitReport(rev1Cmd);

    // Simuler une course : la décision A lit rev 1, mais juste avant son TransactWriteItems,
    // rev 1 est rejetée et l'employé renvoie rev 2 (qui redevient `submitted` !).
    sim.setBeforeTransact(async () => {
      await repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: MANAGER_HT_CE,
        decision: 'rejected',
        reviewNote: 'À compléter.',
        reviewedAt: '2026-11-02T10:00:00.000Z',
        expectedRevision: 1,
      });
      await repo.submitReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        userId: EMPLOYEE_HT,
        idempotencyKey: 'cas-rev2',
        payloadFingerprint: computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, {
          comment: 'Rev 2 complétée',
          previousRevision: 1,
          photos: [],
        }),
        previousRevision: 1,
        report: {
          ...rev1Cmd.report,
          id: deterministicReportId(ORG_A, FARM_HT, TASK_ID, 2),
          revision: 2,
          comment: 'Rev 2 complétée',
          submittedAt: '2026-11-02T10:05:00.000Z',
        },
        expiresAtEpochSeconds: Math.floor(FIXED_NOW.getTime() / 1000) + 86400,
      });
    });

    // Le CAS sur revision=1 doit rejeter la décision concurrente en 409 sans toucher rev 2.
    await expect(
      repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: MANAGER_HT_CE,
        decision: 'validated',
        reviewNote: 'Validation obsolète sur rev 1',
        reviewedAt: '2026-11-02T10:06:00.000Z',
        expectedRevision: 1,
      }),
    ).rejects.toMatchObject({ status: 409, code: 'CONFLICT' });

    const stillRev2 = await repo.findReportByTask(ORG_A, FARM_HT, TASK_ID);
    expect(stillRev2?.revision).toBe(2);
    expect(stillRev2?.validationStatus).toBe('submitted');

    // Enchaîner jusqu'à la révision 10 puis vérifier le refus déterministe en 422 BUSINESS_RULE_VIOLATION.
    for (let rev = 2; rev < 10; rev += 1) {
      await repo.reviewReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        reviewerUserId: MANAGER_HT_CE,
        decision: 'rejected',
        reviewNote: `Retour ${rev}`,
        reviewedAt: `2026-11-02T11:0${rev}:00.000Z`,
        expectedRevision: rev,
      });
      await repo.submitReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        userId: EMPLOYEE_HT,
        idempotencyKey: `limit-rev-${rev + 1}`,
        payloadFingerprint: computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, {
          comment: `Rev ${rev + 1}`,
          previousRevision: rev,
          photos: [],
        }),
        previousRevision: rev,
        report: {
          ...rev1Cmd.report,
          id: deterministicReportId(ORG_A, FARM_HT, TASK_ID, rev + 1),
          revision: rev + 1,
          comment: `Rev ${rev + 1}`,
          submittedAt: `2026-11-02T11:1${rev}:00.000Z`,
        },
        expiresAtEpochSeconds: Math.floor(FIXED_NOW.getTime() / 1000) + 86400,
      });
    }

    // Rejet de la révision 10 puis tentative de révision 11 -> 422 BUSINESS_RULE_VIOLATION.
    await repo.reviewReport({
      organizationId: ORG_A,
      farmId: FARM_HT,
      taskId: TASK_ID,
      reviewerUserId: MANAGER_HT_CE,
      decision: 'rejected',
      reviewNote: 'Retour 10',
      reviewedAt: '2026-11-02T12:00:00.000Z',
      expectedRevision: 10,
    });
    await expect(
      repo.submitReport({
        organizationId: ORG_A,
        farmId: FARM_HT,
        taskId: TASK_ID,
        userId: EMPLOYEE_HT,
        idempotencyKey: 'limit-rev-11',
        payloadFingerprint: computeReportPayloadFingerprint(ORG_A, FARM_HT, TASK_ID, {
          comment: 'Rev 11 interdite',
          previousRevision: 10,
          photos: [],
        }),
        previousRevision: 10,
        report: {
          ...rev1Cmd.report,
          id: deterministicReportId(ORG_A, FARM_HT, TASK_ID, 10),
          revision: 10,
          comment: 'Rev 11 interdite',
          submittedAt: '2026-11-02T12:05:00.000Z',
        },
        expiresAtEpochSeconds: Math.floor(FIXED_NOW.getTime() / 1000) + 86400,
      }),
    ).rejects.toMatchObject({ status: 422, code: 'BUSINESS_RULE_VIOLATION' });
  });
});
