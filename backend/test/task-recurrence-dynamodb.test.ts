import { describe, expect, it } from 'vitest';
import {
  CREATE_IF_ABSENT_CONDITION,
  SERIES_SORT_KEY_PREFIX,
  TASK_SORT_KEY_PREFIX,
  createDynamoDbTaskRecurrenceRepository,
  farmPartitionKey,
  seriesSortKey,
  taskSortKey,
  type DynamoDbPutItemInput,
  type DynamoDbQueryInput,
  type DynamoDbQueryOutput,
  type DynamoDbTasksClient,
} from '../src/adapters/dynamodb/task-recurrence.js';
import { createFixtureRepositories, loadFixtures } from '../src/adapters/memory/fixtures.js';
import { TaskSchema, type Task } from '../src/modules/tasks/model.js';
import { TaskSeriesSchema, occurrenceId, type TaskSeries } from '../src/modules/tasks/recurrence.js';
import { createTaskRecurrenceService } from '../src/modules/tasks/recurrence-service.js';
import { AppError } from '../src/shared/errors.js';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_HT,
  FARM_B,
  FARM_CE,
  FARM_HT,
  MANAGER_HT_CE,
  ORG_A,
  ORG_B,
} from './helpers.js';

// Toutes les données de ce fichier sont entièrement fictives.
// Note : les tests ci-dessous utilisent une simulation locale en mémoire (mock de client injecté),
// et non un émulateur DynamoDB Local ni un service AWS réel.

const FICTIVE_TABLE_NAME = 'fianakams-test-Tasks';

function createConditionalCheckFailedError(): Error {
  const err = new Error('The conditional request failed');
  err.name = 'ConditionalCheckFailedException';
  return err;
}

interface SimulatedDynamoDbOptions {
  readonly expectedTableName?: string;
  readonly pageSize?: number;
  readonly beforePut?: (input: DynamoDbPutItemInput) => Promise<void>;
}

/**
 * Simulation locale en mémoire (mock de client DynamoDB injecté) reproduisant la clé composite
 * `(pk, sk)`, l'écriture conditionnelle `attribute_not_exists(pk) AND attribute_not_exists(sk)`
 * et la pagination `Query` par préfixe de `sk`. Ne remplace pas un émulateur DynamoDB Local.
 */
function createSimulatedDynamoDbClient(options: SimulatedDynamoDbOptions = {}) {
  const expectedTableName = options.expectedTableName ?? FICTIVE_TABLE_NAME;
  const store = new Map<string, Record<string, unknown>>();
  const putCalls: DynamoDbPutItemInput[] = [];
  const queryCalls: DynamoDbQueryInput[] = [];

  function compositeKey(pk: string, sk: string): string {
    return `${pk}\u0000${sk}`;
  }

  function seedSeries(series: TaskSeries): void {
    const validated = TaskSeriesSchema.parse(series);
    const pk = farmPartitionKey(validated.organizationId, validated.farmId);
    const sk = seriesSortKey(validated.id);
    store.set(compositeKey(pk, sk), structuredClone({ pk, sk, entityType: 'TASK_SERIES', ...validated }));
  }

  function seedTask(task: Task): void {
    const validated = TaskSchema.parse(task);
    const pk = farmPartitionKey(validated.organizationId, validated.farmId);
    const sk = taskSortKey(validated.id);
    store.set(compositeKey(pk, sk), structuredClone({ pk, sk, entityType: 'TASK', ...validated }));
  }

  const client: DynamoDbTasksClient = {
    async putItem(input: DynamoDbPutItemInput): Promise<void> {
      putCalls.push(structuredClone(input));
      if (input.TableName !== expectedTableName) {
        const err = new Error(`Requested resource not found: Table: ${input.TableName}`);
        err.name = 'ResourceNotFoundException';
        throw err;
      }

      if (options.beforePut) {
        await options.beforePut(structuredClone(input));
      }

      const pk = input.Item.pk;
      const sk = input.Item.sk;
      if (typeof pk !== 'string' || typeof sk !== 'string') {
        const err = new Error('One or more parameter values were invalid: Missing key pk/sk');
        err.name = 'ValidationException';
        throw err;
      }

      const key = compositeKey(pk, sk);
      if (input.ConditionExpression === CREATE_IF_ABSENT_CONDITION && store.has(key)) {
        throw createConditionalCheckFailedError();
      }
      store.set(key, structuredClone(input.Item));
    },

    async query(input: DynamoDbQueryInput): Promise<DynamoDbQueryOutput> {
      queryCalls.push(structuredClone(input));
      if (input.TableName !== expectedTableName) {
        const err = new Error(`Requested resource not found: Table: ${input.TableName}`);
        err.name = 'ResourceNotFoundException';
        throw err;
      }

      const pk = input.ExpressionAttributeValues[':pk'];
      const skPrefix = input.ExpressionAttributeValues[':skPrefix'];
      if (typeof pk !== 'string' || typeof skPrefix !== 'string') {
        const err = new Error('Invalid query expression values');
        err.name = 'ValidationException';
        throw err;
      }

      const matching = [...store.values()]
        .filter((item) => item.pk === pk && typeof item.sk === 'string' && item.sk.startsWith(skPrefix))
        .sort((a, b) => String(a.sk).localeCompare(String(b.sk)));

      const startAfterSk =
        typeof input.ExclusiveStartKey?.sk === 'string' ? input.ExclusiveStartKey.sk : undefined;
      const startIndex =
        startAfterSk === undefined ? 0 : matching.findIndex((item) => String(item.sk) > startAfterSk);
      const effectiveStart = startIndex === -1 ? matching.length : startIndex;
      const pageSize = options.pageSize ?? matching.length;
      const slice = matching.slice(effectiveStart, effectiveStart + pageSize);
      const hasMore = effectiveStart + slice.length < matching.length;
      const lastItem = slice[slice.length - 1];

      return {
        Items: slice.map((item) => structuredClone(item)),
        ...(hasMore && lastItem ? { LastEvaluatedKey: { pk: lastItem.pk, sk: lastItem.sk } } : {}),
      };
    },
  };

  return { client, store, putCalls, queryCalls, seedSeries, seedTask };
}

function makeTask(overrides: Partial<Task> = {}): Task {
  return TaskSchema.parse({
    id: '00000000-0000-4000-8000-00000000d001',
    organizationId: ORG_A,
    farmId: FARM_HT,
    activity: 'crops',
    title: 'Tâche fictive DynamoDB',
    assigneeUserId: EMPLOYEE_HT,
    localDate: '2026-02-28',
    priority: 'normal',
    status: 'todo',
    ...overrides,
  });
}

function makeSeries(overrides: Partial<TaskSeries> = {}): TaskSeries {
  return TaskSeriesSchema.parse({
    id: '00000000-0000-4000-8000-00000000d101',
    organizationId: ORG_A,
    farmId: FARM_HT,
    activity: 'crops',
    title: 'Relevé mensuel fictif',
    assigneeUserId: EMPLOYEE_HT,
    priority: 'normal',
    notes: 'Consigne fictive de série.',
    frequency: 'monthly',
    interval: 1,
    timezone: 'Indian/Antananarivo',
    startDate: '2026-01-31',
    ruleVersion: 1,
    ...overrides,
  });
}

function createBarrier(parties: number): () => Promise<void> {
  let arrived = 0;
  let release!: () => void;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  return async () => {
    arrived += 1;
    if (arrived >= parties) {
      release();
    }
    await gate;
  };
}

async function expectAppError(promise: Promise<unknown>, code: AppError['code'], status: number) {
  try {
    await promise;
    expect.unreachable(`Erreur ${code} (${status}) attendue.`);
  } catch (error) {
    expect(error).toBeInstanceOf(AppError);
    const appError = error as AppError;
    expect(appError.code).toBe(code);
    expect(appError.status).toBe(status);
  }
}

describe('adaptateur DynamoDB TaskRecurrenceRepository (simulation locale par client injecté)', () => {
  it('écrit sous clé stable cloisonnée entreprise+ferme avec condition attribute_not_exists et sans écrasement', async () => {
    const sim = createSimulatedDynamoDbClient();
    const repo = createDynamoDbTaskRecurrenceRepository({
      client: sim.client,
      tableName: FICTIVE_TABLE_NAME,
    });

    const first = makeTask({
      title: 'Titre initial',
      priority: 'high',
      status: 'done',
      notes: 'Compte rendu fictif déjà validé',
    });
    const duplicateAttempt = makeTask({
      title: 'Titre qui ne doit jamais écraser',
      priority: 'low',
      status: 'todo',
      notes: undefined,
    });

    expect(await repo.createTaskIfAbsent(first)).toBe('created');
    expect(await repo.createTaskIfAbsent(duplicateAttempt)).toBe('already_exists');

    expect(sim.putCalls).toHaveLength(2);
    expect(sim.putCalls[0]).toEqual({
      TableName: FICTIVE_TABLE_NAME,
      ConditionExpression: CREATE_IF_ABSENT_CONDITION,
      Item: {
        pk: `ORG#${ORG_A}#FARM#${FARM_HT}`,
        sk: `${TASK_SORT_KEY_PREFIX}${first.id}`,
        entityType: 'TASK',
        ...first,
      },
    });
    // `notes` absent ne doit pas être sérialisé en `undefined` dans l'item DynamoDB.
    const secondPut = sim.putCalls[1];
    expect(secondPut).toBeDefined();
    expect(secondPut && 'notes' in secondPut.Item).toBe(false);

    // L'enregistrement initial est intact, sans écrasement.
    const stored = await repo.listTasks(ORG_A, FARM_HT);
    expect(stored).toEqual([first]);
  });

  it('cloisonne strictement entreprise et ferme même si un identifiant de tâche est identique', async () => {
    const sim = createSimulatedDynamoDbClient();
    const repo = createDynamoDbTaskRecurrenceRepository({
      client: sim.client,
      tableName: FICTIVE_TABLE_NAME,
    });

    const sharedTaskId = '00000000-0000-4000-8000-00000000d202';
    const taskOrgAFarmHt = makeTask({ id: sharedTaskId, organizationId: ORG_A, farmId: FARM_HT });
    const taskOrgAFarmCe = makeTask({ id: sharedTaskId, organizationId: ORG_A, farmId: FARM_CE });
    const taskOrgBFarmB = makeTask({
      id: sharedTaskId,
      organizationId: ORG_B,
      farmId: FARM_B,
      assigneeUserId: ADMIN_B,
    });

    expect(await repo.createTaskIfAbsent(taskOrgAFarmHt)).toBe('created');
    expect(await repo.createTaskIfAbsent(taskOrgAFarmCe)).toBe('created');
    expect(await repo.createTaskIfAbsent(taskOrgBFarmB)).toBe('created');

    expect(await repo.listTasks(ORG_A, FARM_HT)).toEqual([taskOrgAFarmHt]);
    expect(await repo.listTasks(ORG_A, FARM_CE)).toEqual([taskOrgAFarmCe]);
    expect(await repo.listTasks(ORG_B, FARM_B)).toEqual([taskOrgBFarmB]);
  });

  it('ne traite que ConditionalCheckFailedException comme doublon et propage toute autre erreur', async () => {
    const conditionalByCodeClient: DynamoDbTasksClient = {
      async putItem() {
        throw { code: 'ConditionalCheckFailedException', message: 'Conflict' };
      },
      async query() {
        return { Items: [] };
      },
    };
    const repoByCode = createDynamoDbTaskRecurrenceRepository({
      client: conditionalByCodeClient,
      tableName: FICTIVE_TABLE_NAME,
    });
    expect(await repoByCode.createTaskIfAbsent(makeTask())).toBe('already_exists');

    const unexpectedErrors = [
      Object.assign(new Error('Throughput exceeded'), {
        name: 'ProvisionedThroughputExceededException',
      }),
      Object.assign(new Error('Access denied'), { name: 'AccessDeniedException' }),
      Object.assign(new Error('Table not found'), { name: 'ResourceNotFoundException' }),
      Object.assign(new Error('Validation error'), { name: 'ValidationException' }),
      new Error('Erreur réseau simulée'),
    ];

    for (const unexpectedError of unexpectedErrors) {
      const failingClient: DynamoDbTasksClient = {
        async putItem() {
          throw unexpectedError;
        },
        async query() {
          return { Items: [] };
        },
      };
      const repo = createDynamoDbTaskRecurrenceRepository({
        client: failingClient,
        tableName: FICTIVE_TABLE_NAME,
      });

      await expect(repo.createTaskIfAbsent(makeTask())).rejects.toBe(unexpectedError);
    }
  });

  it('gère la pagination DynamoDB et trie de façon stable listSeries et listTasks', async () => {
    const sim = createSimulatedDynamoDbClient({ pageSize: 1 });
    const s1 = makeSeries({ id: '00000000-0000-4000-8000-00000000d302' });
    const s2 = makeSeries({ id: '00000000-0000-4000-8000-00000000d301' });
    const otherFarmSeries = makeSeries({
      id: '00000000-0000-4000-8000-00000000d303',
      farmId: FARM_CE,
    });
    sim.seedSeries(s1);
    sim.seedSeries(s2);
    sim.seedSeries(otherFarmSeries);

    const tLate = makeTask({
      id: '00000000-0000-4000-8000-00000000d401',
      localDate: '2026-03-31',
    });
    const tEarlyB = makeTask({
      id: '00000000-0000-4000-8000-00000000d403',
      localDate: '2026-02-28',
    });
    const tEarlyA = makeTask({
      id: '00000000-0000-4000-8000-00000000d402',
      localDate: '2026-02-28',
    });
    sim.seedTask(tLate);
    sim.seedTask(tEarlyB);
    sim.seedTask(tEarlyA);

    const repo = createDynamoDbTaskRecurrenceRepository({
      client: sim.client,
      tableName: FICTIVE_TABLE_NAME,
    });

    const series = await repo.listSeries(ORG_A, FARM_HT);
    expect(series.map((s) => s.id)).toEqual([s2.id, s1.id]);

    const tasks = await repo.listTasks(ORG_A, FARM_HT);
    expect(tasks.map((t) => `${t.localDate}:${t.id}`)).toEqual([
      `2026-02-28:${tEarlyA.id}`,
      `2026-02-28:${tEarlyB.id}`,
      `2026-03-31:${tLate.id}`,
    ]);

    expect(
      sim.queryCalls.some((call) => call.ExpressionAttributeValues[':skPrefix'] === SERIES_SORT_KEY_PREFIX),
    ).toBe(true);
    expect(
      sim.queryCalls.some((call) => call.ExpressionAttributeValues[':skPrefix'] === TASK_SORT_KEY_PREFIX),
    ).toBe(true);
  });

  it('refuse un nom de table vide à la construction', () => {
    const sim = createSimulatedDynamoDbClient();
    expect(() =>
      createDynamoDbTaskRecurrenceRepository({
        client: sim.client,
        tableName: '   ',
      }),
    ).toThrow(/Nom de table DynamoDB requis/i);
  });

  it('rejette en lecture toute ligne listTasks incohérente (pk, sk ou périmètre métier) sans fuite de données', async () => {
    const validTask = makeTask({
      id: '00000000-0000-4000-8000-00000000d501',
      title: 'Donnée sensible fictive tâche',
      notes: 'Note secrète fictive',
    });
    const validPk = farmPartitionKey(ORG_A, FARM_HT);
    const validSk = taskSortKey(validTask.id);

    const inconsistentItems: Record<string, unknown>[] = [
      // Mauvaise partition pk
      { ...validTask, pk: farmPartitionKey(ORG_B, FARM_B), sk: validSk, entityType: 'TASK' },
      // Mauvaise clé de tri sk (ne correspond pas à TASK#<id>)
      {
        ...validTask,
        pk: validPk,
        sk: taskSortKey('00000000-0000-4000-8000-00000000d599'),
        entityType: 'TASK',
      },
      // Contenu métier hors périmètre (autre ferme) sous bonne clé pk
      { ...validTask, farmId: FARM_CE, pk: validPk, sk: validSk, entityType: 'TASK' },
      // Contenu métier hors périmètre (autre entreprise) sous bonne clé pk
      { ...validTask, organizationId: ORG_B, pk: validPk, sk: validSk, entityType: 'TASK' },
    ];

    for (const badItem of inconsistentItems) {
      const client: DynamoDbTasksClient = {
        async putItem() {},
        async query() {
          return { Items: [badItem] };
        },
      };
      const repo = createDynamoDbTaskRecurrenceRepository({
        client,
        tableName: FICTIVE_TABLE_NAME,
      });

      await expect(repo.listTasks(ORG_A, FARM_HT)).rejects.toThrowError(
        /Enregistrement DynamoDB (incohérent|hors périmètre)/,
      );
      try {
        await repo.listTasks(ORG_A, FARM_HT);
      } catch (error) {
        const message = (error as Error).message;
        expect(message).not.toContain(validTask.id);
        expect(message).not.toContain(ORG_A);
        expect(message).not.toContain(ORG_B);
        expect(message).not.toContain(FARM_HT);
        expect(message).not.toContain('Donnée sensible fictive');
        expect(message).not.toContain('Note secrète fictive');
      }
    }
  });

  it('rejette en lecture toute ligne listSeries incohérente (pk, sk ou périmètre métier) sans fuite de données', async () => {
    const validSeries = makeSeries({
      id: '00000000-0000-4000-8000-00000000d601',
      title: 'Donnée sensible fictive série',
      notes: 'Consigne secrète fictive',
    });
    const validPk = farmPartitionKey(ORG_A, FARM_HT);
    const validSk = seriesSortKey(validSeries.id);

    const inconsistentItems: Record<string, unknown>[] = [
      { ...validSeries, pk: farmPartitionKey(ORG_B, FARM_B), sk: validSk, entityType: 'TASK_SERIES' },
      {
        ...validSeries,
        pk: validPk,
        sk: seriesSortKey('00000000-0000-4000-8000-00000000d699'),
        entityType: 'TASK_SERIES',
      },
      { ...validSeries, farmId: FARM_CE, pk: validPk, sk: validSk, entityType: 'TASK_SERIES' },
      { ...validSeries, organizationId: ORG_B, pk: validPk, sk: validSk, entityType: 'TASK_SERIES' },
    ];

    for (const badItem of inconsistentItems) {
      const client: DynamoDbTasksClient = {
        async putItem() {},
        async query() {
          return { Items: [badItem] };
        },
      };
      const repo = createDynamoDbTaskRecurrenceRepository({
        client,
        tableName: FICTIVE_TABLE_NAME,
      });

      await expect(repo.listSeries(ORG_A, FARM_HT)).rejects.toThrowError(
        /Enregistrement DynamoDB (incohérent|hors périmètre)/,
      );
      try {
        await repo.listSeries(ORG_A, FARM_HT);
      } catch (error) {
        const message = (error as Error).message;
        expect(message).not.toContain(validSeries.id);
        expect(message).not.toContain(ORG_A);
        expect(message).not.toContain(ORG_B);
        expect(message).not.toContain(FARM_HT);
        expect(message).not.toContain('Donnée sensible fictive');
        expect(message).not.toContain('Consigne secrète fictive');
      }
    }
  });

  it('traite un LastEvaluatedKey vide comme fin de pagination', async () => {
    const task = makeTask({ id: '00000000-0000-4000-8000-00000000d701' });
    let calls = 0;
    const client: DynamoDbTasksClient = {
      async putItem() {},
      async query() {
        calls += 1;
        return {
          Items: [
            {
              ...task,
              pk: farmPartitionKey(ORG_A, FARM_HT),
              sk: taskSortKey(task.id),
              entityType: 'TASK',
            },
          ],
          LastEvaluatedKey: {},
        };
      },
    };
    const repo = createDynamoDbTaskRecurrenceRepository({
      client,
      tableName: FICTIVE_TABLE_NAME,
    });

    const tasks = await repo.listTasks(ORG_A, FARM_HT);
    expect(tasks).toEqual([task]);
    expect(calls).toBe(1);
  });

  it('rejette un curseur LastEvaluatedKey hors périmètre sans fuite de données', async () => {
    const validPk = farmPartitionKey(ORG_A, FARM_HT);
    const outOfScopeCursors: Readonly<Record<string, unknown>>[] = [
      { pk: farmPartitionKey(ORG_B, FARM_B), sk: taskSortKey('00000000-0000-4000-8000-00000000d710') },
      { pk: validPk, sk: seriesSortKey('00000000-0000-4000-8000-00000000d711') },
      { pk: validPk },
    ];

    for (const badCursor of outOfScopeCursors) {
      let calls = 0;
      const client: DynamoDbTasksClient = {
        async putItem() {},
        async query() {
          calls += 1;
          return { Items: [], LastEvaluatedKey: badCursor };
        },
      };
      const repo = createDynamoDbTaskRecurrenceRepository({
        client,
        tableName: FICTIVE_TABLE_NAME,
      });

      try {
        await repo.listTasks(ORG_A, FARM_HT);
        expect.unreachable('Curseur hors périmètre attendu en erreur.');
      } catch (error) {
        const message = (error as Error).message;
        expect(message).toMatch(/Curseur de pagination DynamoDB hors périmètre/);
        expect(message).not.toContain(ORG_A);
        expect(message).not.toContain(ORG_B);
        expect(message).not.toContain(FARM_HT);
      }
      expect(calls).toBe(1);
    }
  });

  it('détecte un curseur LastEvaluatedKey répété pour éviter une pagination sans fin', async () => {
    const repeatedCursor = {
      pk: farmPartitionKey(ORG_A, FARM_HT),
      sk: taskSortKey('00000000-0000-4000-8000-00000000d720'),
    };
    let calls = 0;
    const client: DynamoDbTasksClient = {
      async putItem() {},
      async query() {
        calls += 1;
        return { Items: [], LastEvaluatedKey: repeatedCursor };
      },
    };
    const repo = createDynamoDbTaskRecurrenceRepository({
      client,
      tableName: FICTIVE_TABLE_NAME,
    });

    await expect(repo.listTasks(ORG_A, FARM_HT)).rejects.toThrowError(
      /Curseur de pagination DynamoDB répété/,
    );
    expect(calls).toBe(2);
  });
});

describe('service de récurrence branché sur l’adaptateur DynamoDB simulé', () => {
  it('deux matérialisations concurrentes créent chaque occurrence une seule fois et préservent l’existant', async () => {
    const fixtures = createFixtureRepositories(await loadFixtures());
    const series = makeSeries({
      frequency: 'monthly',
      interval: 1,
      startDate: '2026-01-31',
    });

    const febId = occurrenceId(series.id, series.ruleVersion, '2026-02-28');
    const marchId = occurrenceId(series.id, series.ruleVersion, '2026-03-31');
    const alreadySavedFeb = makeTask({
      id: febId,
      localDate: '2026-02-28',
      title: 'Saisie terrain déjà enregistrée',
      status: 'done',
      priority: 'high',
      notes: 'Ne doit jamais être écrasé.',
    });

    const barriers = new Map<string, () => Promise<void>>();
    const sim = createSimulatedDynamoDbClient({
      beforePut: async (input) => {
        const sk = String(input.Item.sk);
        let wait = barriers.get(sk);
        if (!wait) {
          wait = createBarrier(2);
          barriers.set(sk, wait);
        }
        await wait();
      },
    });
    sim.seedSeries(series);
    sim.seedTask(alreadySavedFeb);

    const recurrence = createDynamoDbTaskRecurrenceRepository({
      client: sim.client,
      tableName: FICTIVE_TABLE_NAME,
    });
    const service = createTaskRecurrenceService({
      organizations: fixtures.organizations,
      farms: fixtures.farms,
      recurrence,
    });

    const input = {
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-28T06:00:00.000Z'),
      horizonDays: 31,
    };

    const [runA, runB] = await Promise.all([
      service.materializeForFarm(input),
      service.materializeForFarm(input),
    ]);

    expect(runA.skippedIds).toContain(febId);
    expect(runB.skippedIds).toContain(febId);
    expect(runA.created.length + runB.created.length).toBe(1);
    expect([...runA.created, ...runB.created].map((t) => t.id)).toEqual([marchId]);

    const stored = await recurrence.listTasks(ORG_A, FARM_HT);
    expect(stored).toHaveLength(2);
    expect(stored.find((t) => t.id === febId)).toEqual(alreadySavedFeb);
    expect(stored.find((t) => t.id === marchId)?.localDate).toBe('2026-03-31');
  });

  it('préserve les autorisations existantes sans aucune écriture ni lecture DynamoDB en cas de refus', async () => {
    const fixtures = createFixtureRepositories(await loadFixtures());
    const sim = createSimulatedDynamoDbClient();
    sim.seedSeries(makeSeries());

    const recurrence = createDynamoDbTaskRecurrenceRepository({
      client: sim.client,
      tableName: FICTIVE_TABLE_NAME,
    });
    const service = createTaskRecurrenceService({
      organizations: fixtures.organizations,
      farms: fixtures.farms,
      recurrence,
    });
    const now = new Date('2026-02-01T06:00:00.000Z');

    await expectAppError(
      service.materializeForFarm({ actor: null, organizationId: ORG_A, farmId: FARM_HT, now }),
      'UNAUTHENTICATED',
      401,
    );
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: EMPLOYEE_HT },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'FORBIDDEN',
      403,
    );
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_B },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'NOT_FOUND',
      404,
    );

    expect(sim.queryCalls).toHaveLength(0);
    expect(sim.putCalls).toHaveLength(0);
  });

  it('propage une erreur DynamoDB non conditionnelle à travers le service', async () => {
    const fixtures = createFixtureRepositories(await loadFixtures());
    const sim = createSimulatedDynamoDbClient();
    sim.seedSeries(makeSeries());

    const throttlingError = Object.assign(new Error('Throttled'), {
      name: 'ProvisionedThroughputExceededException',
    });
    const faultyClient: DynamoDbTasksClient = {
      query: (input) => sim.client.query(input),
      async putItem() {
        throw throttlingError;
      },
    };

    const recurrence = createDynamoDbTaskRecurrenceRepository({
      client: faultyClient,
      tableName: FICTIVE_TABLE_NAME,
    });
    const service = createTaskRecurrenceService({
      organizations: fixtures.organizations,
      farms: fixtures.farms,
      recurrence,
    });

    await expect(
      service.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('2026-02-01T06:00:00.000Z'),
        horizonDays: 30,
      }),
    ).rejects.toBe(throttlingError);
  });
});
