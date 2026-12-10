import { TaskSchema, type Task } from '../../modules/tasks/model.js';
import {
  TaskReportSchema,
  type ConfirmTaskReportPhotoCommand,
  type SubmitTaskReportCommand,
  type SubmitTaskReportResult,
  type TaskReport,
  type TaskReportPhoto,
  type TaskReportsRepository,
} from '../../modules/tasks/report-model.js';
import { errors } from '../../shared/errors.js';
import { UuidSchema } from '../../shared/schemas.js';
import { CREATE_IF_ABSENT_CONDITION, farmPartitionKey, taskSortKey } from './task-recurrence.js';

export const REPORT_SORT_KEY_PREFIX = 'REPORT#';
export const IDEMPOTENCY_ACTION_SUBMIT_REPORT = 'task_report_submit';

export interface DynamoDbGetItemInput {
  readonly TableName: string;
  readonly Key: Readonly<Record<string, unknown>>;
  readonly ConsistentRead?: boolean;
}

export interface DynamoDbGetItemOutput {
  readonly Item?: Record<string, unknown>;
}

export type DynamoDbTransactWriteItem =
  | {
      readonly Put: {
        readonly TableName: string;
        readonly Item: Record<string, unknown>;
        readonly ConditionExpression?: string;
      };
    }
  | {
      readonly Update: {
        readonly TableName: string;
        readonly Key: Readonly<Record<string, unknown>>;
        readonly UpdateExpression: string;
        readonly ConditionExpression: string;
        readonly ExpressionAttributeNames?: Readonly<Record<string, string>>;
        readonly ExpressionAttributeValues?: Readonly<Record<string, unknown>>;
      };
    };

export interface DynamoDbTransactWriteItemsInput {
  readonly TransactItems: readonly DynamoDbTransactWriteItem[];
}

/**
 * Port minimal d'accès documentaire DynamoDB injectable pour les comptes rendus et l'idempotence
 * (compatible avec une fine enveloppe autour du SDK AWS v3 `DynamoDBDocumentClient`).
 */
export interface DynamoDbTaskReportsClient {
  getItem(input: DynamoDbGetItemInput): Promise<DynamoDbGetItemOutput>;
  transactWriteItems(input: DynamoDbTransactWriteItemsInput): Promise<void>;
}

export interface DynamoDbTaskReportsRepositoryOptions {
  readonly client: DynamoDbTaskReportsClient;
  readonly tasksTableName: string;
  readonly idempotencyTableName: string;
}

export function reportSortKey(taskId: string): string {
  const id = UuidSchema.parse(taskId);
  return `${REPORT_SORT_KEY_PREFIX}${id}`;
}

export function idempotencyPartitionKey(organizationId: string, userId: string): string {
  const org = UuidSchema.parse(organizationId);
  const user = UuidSchema.parse(userId);
  return `ORG#${org}#USER#${user}`;
}

export function idempotencySortKey(action: string, idempotencyKey: string): string {
  return `IDEMP#${action}#${idempotencyKey}`;
}

export function isTransactionCanceledError(error: unknown): boolean {
  if (typeof error !== 'object' || error === null) return false;
  const candidate = error as { name?: unknown; code?: unknown };
  return (
    candidate.name === 'TransactionCanceledException' || candidate.code === 'TransactionCanceledException'
  );
}

function stripStorageKeys(item: Record<string, unknown>): Record<string, unknown> {
  const domain: Record<string, unknown> = {};
  for (const [key, value] of Object.entries(item)) {
    if (key !== 'pk' && key !== 'sk' && key !== 'entityType') {
      domain[key] = value;
    }
  }
  return domain;
}

function parseStoredReport(
  item: Record<string, unknown>,
  expectedOrg: string,
  expectedFarm: string,
  expectedTaskId: string,
): TaskReport {
  const expectedPk = farmPartitionKey(expectedOrg, expectedFarm);
  const expectedSk = reportSortKey(expectedTaskId);
  if (item.pk !== expectedPk || item.sk !== expectedSk) {
    throw new Error('Enregistrement DynamoDB de compte rendu incohérent avec sa clé.');
  }
  const parsed = TaskReportSchema.safeParse(stripStorageKeys(item));
  if (!parsed.success) {
    throw new Error('Enregistrement DynamoDB de compte rendu invalide.');
  }
  if (
    parsed.data.organizationId !== expectedOrg ||
    parsed.data.farmId !== expectedFarm ||
    parsed.data.taskId !== expectedTaskId
  ) {
    throw new Error('Enregistrement DynamoDB de compte rendu hors périmètre.');
  }
  return parsed.data;
}

function parseStoredTask(
  item: Record<string, unknown>,
  expectedOrg: string,
  expectedFarm: string,
  expectedTaskId: string,
): Task {
  const expectedPk = farmPartitionKey(expectedOrg, expectedFarm);
  const expectedSk = taskSortKey(expectedTaskId);
  if (item.pk !== expectedPk || item.sk !== expectedSk) {
    throw new Error('Enregistrement DynamoDB de tâche incohérent avec sa clé.');
  }
  const parsed = TaskSchema.safeParse(stripStorageKeys(item));
  if (!parsed.success || parsed.data.organizationId !== expectedOrg || parsed.data.farmId !== expectedFarm) {
    throw new Error('Enregistrement DynamoDB de tâche invalide ou hors périmètre.');
  }
  return parsed.data;
}

function parseIdempotencyItem(
  item: Record<string, unknown>,
  expectedFingerprint: string,
  expectedOrg: string,
  expectedFarm: string,
  expectedTaskId: string,
): TaskReport {
  if (typeof item.payloadFingerprint !== 'string') {
    throw new Error('Enregistrement DynamoDB d’idempotence invalide.');
  }
  if (item.payloadFingerprint !== expectedFingerprint) {
    throw errors.conflict('Cette clé d’idempotence a déjà été utilisée avec un autre contenu.');
  }
  const parsed = TaskReportSchema.safeParse(item.report);
  if (
    !parsed.success ||
    parsed.data.organizationId !== expectedOrg ||
    parsed.data.farmId !== expectedFarm ||
    parsed.data.taskId !== expectedTaskId
  ) {
    throw new Error('Réponse sauvegardée dans l’enregistrement d’idempotence invalide.');
  }
  return parsed.data;
}

/**
 * Adaptateur DynamoDB durable des comptes rendus de tâche (tables `Tasks` et `Idempotency`).
 * - Vérifie l'existence et l'assignation actuelle de la tâche avant tout replay d'idempotence.
 * - Écrit atomiquement le compte rendu, l'enregistrement d'idempotence (avec TTL) et la
 *   transition de statut de la tâche (`todo`/`in_progress` → `submitted`) dans une seule
 *   transaction `TransactWriteItems`.
 * - Sur `TransactionCanceledException`, relit de manière fortement cohérente pour distinguer
 *   un replay idempotent, une réassignation (`403`), une tâche close (`422`) ou un conflit
 *   fonctionnel confirmé (`409`) ; une annulation transitoire (course, throttling ou erreur
 *   fournisseur sans conflit confirmé en base) est propagée telle quelle.
 * - Même après expiration TTL de la table `Idempotency`, la clé durable `REPORT#{taskId}` et
 *   la condition de statut de la tâche empêchent toute double soumission.
 */
export function createDynamoDbTaskReportsRepository(
  options: DynamoDbTaskReportsRepositoryOptions,
): TaskReportsRepository {
  const tasksTableName = options.tasksTableName.trim();
  const idempotencyTableName = options.idempotencyTableName.trim();
  if (tasksTableName.length === 0 || idempotencyTableName.length === 0) {
    throw new Error('Noms de tables DynamoDB Tasks et Idempotency requis.');
  }

  async function requireAssignedTask(
    org: string,
    farm: string,
    taskId: string,
    userId: string,
  ): Promise<Task> {
    const taskResult = await options.client.getItem({
      TableName: tasksTableName,
      Key: { pk: farmPartitionKey(org, farm), sk: taskSortKey(taskId) },
      ConsistentRead: true,
    });
    if (!taskResult.Item) {
      throw errors.notFound();
    }
    const task = parseStoredTask(taskResult.Item, org, farm, taskId);
    if (task.assigneeUserId !== userId) {
      throw errors.forbidden('Seule la personne assignée à la tâche peut soumettre son compte rendu.');
    }
    return task;
  }

  async function readIdempotencyReplay(
    idempPk: string,
    idempSk: string,
    expectedFingerprint: string,
    org: string,
    farm: string,
    taskId: string,
  ): Promise<TaskReport | null> {
    const result = await options.client.getItem({
      TableName: idempotencyTableName,
      Key: { pk: idempPk, sk: idempSk },
      ConsistentRead: true,
    });
    if (!result.Item) return null;
    return parseIdempotencyItem(result.Item, expectedFingerprint, org, farm, taskId);
  }

  return {
    async findReportByTask(
      organizationId: string,
      farmId: string,
      taskId: string,
    ): Promise<TaskReport | null> {
      const org = UuidSchema.parse(organizationId);
      const farm = UuidSchema.parse(farmId);
      const task = UuidSchema.parse(taskId);
      const result = await options.client.getItem({
        TableName: tasksTableName,
        Key: { pk: farmPartitionKey(org, farm), sk: reportSortKey(task) },
        ConsistentRead: true,
      });
      if (!result.Item) return null;
      return parseStoredReport(result.Item, org, farm, task);
    },

    async submitReport(command: SubmitTaskReportCommand): Promise<SubmitTaskReportResult> {
      const org = UuidSchema.parse(command.organizationId);
      const farm = UuidSchema.parse(command.farmId);
      const taskId = UuidSchema.parse(command.taskId);
      const userId = UuidSchema.parse(command.userId);
      const validatedReport = TaskReportSchema.parse(command.report);

      // Vérifie toujours l'existence et l'assignation actuelle AVANT tout replay d'idempotence.
      const task = await requireAssignedTask(org, farm, taskId, userId);

      const idempPk = idempotencyPartitionKey(org, userId);
      const idempSk = idempotencySortKey(IDEMPOTENCY_ACTION_SUBMIT_REPORT, command.idempotencyKey);

      const existingReplay = await readIdempotencyReplay(
        idempPk,
        idempSk,
        command.payloadFingerprint,
        org,
        farm,
        taskId,
      );
      if (existingReplay) {
        return { kind: 'replayed', report: existingReplay };
      }

      if (task.status === 'done' || task.status === 'cancelled') {
        throw errors.businessRule(
          'Impossible de soumettre un compte rendu sur une tâche déjà terminée ou annulée.',
        );
      }
      if (task.status === 'submitted') {
        throw errors.conflict('Un compte rendu a déjà été soumis pour cette tâche.');
      }

      const taskPk = farmPartitionKey(org, farm);
      const taskSk = taskSortKey(taskId);
      const reportSk = reportSortKey(taskId);

      try {
        await options.client.transactWriteItems({
          TransactItems: [
            {
              Put: {
                TableName: tasksTableName,
                Item: {
                  pk: taskPk,
                  sk: reportSk,
                  entityType: 'TASK_REPORT',
                  ...validatedReport,
                },
                ConditionExpression: CREATE_IF_ABSENT_CONDITION,
              },
            },
            {
              Put: {
                TableName: idempotencyTableName,
                Item: {
                  pk: idempPk,
                  sk: idempSk,
                  entityType: 'IDEMPOTENCY',
                  organizationId: org,
                  userId,
                  action: IDEMPOTENCY_ACTION_SUBMIT_REPORT,
                  payloadFingerprint: command.payloadFingerprint,
                  report: validatedReport,
                  expiresAt: command.expiresAtEpochSeconds,
                },
                ConditionExpression: CREATE_IF_ABSENT_CONDITION,
              },
            },
            {
              Update: {
                TableName: tasksTableName,
                Key: { pk: taskPk, sk: taskSk },
                UpdateExpression: 'SET #status = :submitted',
                ConditionExpression:
                  'attribute_exists(pk) AND assigneeUserId = :userId AND (#status = :todo OR #status = :inProgress)',
                ExpressionAttributeNames: { '#status': 'status' },
                ExpressionAttributeValues: {
                  ':submitted': 'submitted',
                  ':userId': userId,
                  ':todo': 'todo',
                  ':inProgress': 'in_progress',
                },
              },
            },
          ],
        });
        return { kind: 'created', report: validatedReport };
      } catch (error) {
        if (!isTransactionCanceledError(error)) {
          throw error;
        }
        // Relecture forte : ne classer en 409 qu'un conflit fonctionnel confirmé.
        const currentTask = await requireAssignedTask(org, farm, taskId, userId);

        const replayedAfterCancel = await readIdempotencyReplay(
          idempPk,
          idempSk,
          command.payloadFingerprint,
          org,
          farm,
          taskId,
        );
        if (replayedAfterCancel) {
          return { kind: 'replayed', report: replayedAfterCancel };
        }

        if (currentTask.status === 'done' || currentTask.status === 'cancelled') {
          throw errors.businessRule(
            'Impossible de soumettre un compte rendu sur une tâche déjà terminée ou annulée.',
          );
        }

        const existingReport = await options.client.getItem({
          TableName: tasksTableName,
          Key: { pk: taskPk, sk: reportSk },
          ConsistentRead: true,
        });
        if (existingReport.Item || currentTask.status === 'submitted') {
          // Les écritures (rapport, idempotence, statut) étant atomiques, si un rapport est
          // constaté après une relecture d'idempotence vide, refaire une lecture forte de
          // l'idempotence avant de conclure à un vrai conflit.
          const replayedAfterReport = await readIdempotencyReplay(
            idempPk,
            idempSk,
            command.payloadFingerprint,
            org,
            farm,
            taskId,
          );
          if (replayedAfterReport) {
            return { kind: 'replayed', report: replayedAfterReport };
          }
          throw errors.conflict('Un compte rendu a déjà été soumis pour cette tâche.');
        }

        // Aucun conflit fonctionnel confirmé (course transitoire, throttling, erreur fournisseur) :
        // propager l'erreur opérationnelle d'origine (non convertie en 409 définitif).
        throw error;
      }
    },

    async confirmPhotoUpload(command: ConfirmTaskReportPhotoCommand): Promise<TaskReportPhoto> {
      const org = UuidSchema.parse(command.organizationId);
      const farm = UuidSchema.parse(command.farmId);
      const taskId = UuidSchema.parse(command.taskId);
      const photoId = UuidSchema.parse(command.photoId);
      const userId = UuidSchema.parse(command.userId);

      await requireAssignedTask(org, farm, taskId, userId);

      const taskPk = farmPartitionKey(org, farm);
      const reportSk = reportSortKey(taskId);
      const existing = await options.client.getItem({
        TableName: tasksTableName,
        Key: { pk: taskPk, sk: reportSk },
        ConsistentRead: true,
      });
      if (!existing.Item) {
        throw errors.notFound();
      }
      const report = parseStoredReport(existing.Item, org, farm, taskId);
      const photoIndex = report.photos.findIndex((p) => p.id === photoId);
      if (photoIndex === -1) {
        throw errors.notFound();
      }
      const photo = report.photos[photoIndex];
      if (!photo) {
        throw errors.notFound();
      }
      if (photo.status === 'ready') {
        return photo;
      }
      if (photo.status === 'rejected') {
        throw errors.businessRule('Impossible de confirmer une pièce jointe déjà rejetée.');
      }

      const updatedPhoto: TaskReportPhoto = { ...photo, status: 'ready' };

      try {
        await options.client.transactWriteItems({
          TransactItems: [
            {
              Update: {
                TableName: tasksTableName,
                Key: { pk: taskPk, sk: reportSk },
                UpdateExpression: `SET photos[${photoIndex}].#status = :ready`,
                ConditionExpression: `attribute_exists(pk) AND photos[${photoIndex}].id = :photoId AND photos[${photoIndex}].#status = :pending`,
                ExpressionAttributeNames: { '#status': 'status' },
                ExpressionAttributeValues: {
                  ':ready': 'ready',
                  ':pending': 'pending_upload',
                  ':photoId': photoId,
                },
              },
            },
          ],
        });
        return updatedPhoto;
      } catch (error) {
        if (!isTransactionCanceledError(error)) {
          throw error;
        }
        await requireAssignedTask(org, farm, taskId, userId);
        const afterCancel = await options.client.getItem({
          TableName: tasksTableName,
          Key: { pk: taskPk, sk: reportSk },
          ConsistentRead: true,
        });
        if (!afterCancel.Item) {
          throw errors.notFound();
        }
        const currentReport = parseStoredReport(afterCancel.Item, org, farm, taskId);
        const currentPhoto = currentReport.photos.find((p) => p.id === photoId);
        if (!currentPhoto) {
          throw errors.notFound();
        }
        if (currentPhoto.status === 'ready') {
          return currentPhoto;
        }
        if (currentPhoto.status === 'rejected') {
          throw errors.businessRule('Impossible de confirmer une pièce jointe déjà rejetée.');
        }
        throw error;
      }
    },
  };
}
