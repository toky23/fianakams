import { TaskSchema, type Task } from '../../modules/tasks/model.js';
import { TaskSeriesSchema, type TaskSeries } from '../../modules/tasks/recurrence.js';
import type {
  ConditionalCreateResult,
  TaskRecurrenceRepository,
} from '../../modules/tasks/recurrence-service.js';
import { UuidSchema } from '../../shared/schemas.js';

export const TASK_SORT_KEY_PREFIX = 'TASK#';
export const SERIES_SORT_KEY_PREFIX = 'SERIES#';
export const CREATE_IF_ABSENT_CONDITION = 'attribute_not_exists(pk) AND attribute_not_exists(sk)';

export interface DynamoDbPutItemInput {
  readonly TableName: string;
  readonly Item: Record<string, unknown>;
  readonly ConditionExpression?: string;
}

export interface DynamoDbQueryInput {
  readonly TableName: string;
  readonly KeyConditionExpression: string;
  readonly ExpressionAttributeNames?: Readonly<Record<string, string>>;
  readonly ExpressionAttributeValues: Readonly<Record<string, unknown>>;
  readonly ExclusiveStartKey?: Readonly<Record<string, unknown>>;
}

export interface DynamoDbQueryOutput {
  readonly Items?: readonly Record<string, unknown>[];
  readonly LastEvaluatedKey?: Readonly<Record<string, unknown>>;
}

/**
 * Port minimal d'accès documentaire DynamoDB injectable (compatible avec une fine enveloppe autour
 * du SDK AWS v3 `DynamoDBDocumentClient` sans couplage direct au SDK dans ce lot).
 */
export interface DynamoDbTasksClient {
  putItem(input: DynamoDbPutItemInput): Promise<void>;
  query(input: DynamoDbQueryInput): Promise<DynamoDbQueryOutput>;
}

export interface DynamoDbTaskRecurrenceRepositoryOptions {
  readonly client: DynamoDbTasksClient;
  readonly tableName: string;
}

/** Clé de partition cloisonnée entreprise + ferme pour la table `Tasks`. */
export function farmPartitionKey(organizationId: string, farmId: string): string {
  const org = UuidSchema.parse(organizationId);
  const farm = UuidSchema.parse(farmId);
  return `ORG#${org}#FARM#${farm}`;
}

/** Clé de tri stable d'une tâche / occurrence dans sa partition entreprise + ferme. */
export function taskSortKey(taskId: string): string {
  const id = UuidSchema.parse(taskId);
  return `${TASK_SORT_KEY_PREFIX}${id}`;
}

/** Clé de tri stable d'une série récurrente dans sa partition entreprise + ferme. */
export function seriesSortKey(seriesId: string): string {
  const id = UuidSchema.parse(seriesId);
  return `${SERIES_SORT_KEY_PREFIX}${id}`;
}

/**
 * Seul un conflit de condition DynamoDB attendu (`ConditionalCheckFailedException`) indique qu'une
 * occurrence existe déjà sous la clé stable ; toute autre erreur doit être propagée.
 */
export function isConditionalCheckFailedError(error: unknown): boolean {
  if (typeof error !== 'object' || error === null) {
    return false;
  }
  const candidate = error as { name?: unknown; code?: unknown };
  return (
    candidate.name === 'ConditionalCheckFailedException' ||
    candidate.code === 'ConditionalCheckFailedException'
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

function serializeTaskItem(task: Task): Record<string, unknown> {
  const item: Record<string, unknown> = {
    pk: farmPartitionKey(task.organizationId, task.farmId),
    sk: taskSortKey(task.id),
    entityType: 'TASK',
    id: task.id,
    organizationId: task.organizationId,
    farmId: task.farmId,
    activity: task.activity,
    title: task.title,
    assigneeUserId: task.assigneeUserId,
    localDate: task.localDate,
    priority: task.priority,
    status: task.status,
  };
  if (task.notes !== undefined) {
    item.notes = task.notes;
  }
  return item;
}

function cursorSignature(cursor: Readonly<Record<string, unknown>>): string {
  const entries = Object.entries(cursor).sort(([a], [b]) => a.localeCompare(b));
  return JSON.stringify(entries);
}

function validateNextCursor(
  cursor: Readonly<Record<string, unknown>> | undefined,
  expectedPk: string,
  expectedSkPrefix: string,
  seenCursors: Set<string>,
): Readonly<Record<string, unknown>> | undefined {
  if (cursor === undefined || Object.keys(cursor).length === 0) {
    return undefined;
  }

  if (
    typeof cursor.pk !== 'string' ||
    cursor.pk !== expectedPk ||
    typeof cursor.sk !== 'string' ||
    !cursor.sk.startsWith(expectedSkPrefix)
  ) {
    throw new Error('Curseur de pagination DynamoDB hors périmètre ou invalide.');
  }

  const signature = cursorSignature(cursor);
  if (seenCursors.has(signature)) {
    throw new Error('Curseur de pagination DynamoDB répété détecté.');
  }
  seenCursors.add(signature);
  return cursor;
}

function assertItemMatchesStorageKey(
  item: Record<string, unknown>,
  expectedPk: string,
  expectedSk: string,
): void {
  if (item.pk !== expectedPk || item.sk !== expectedSk) {
    throw new Error('Enregistrement DynamoDB incohérent avec la clé de stockage attendue.');
  }
}

async function queryByPrefix(
  client: DynamoDbTasksClient,
  tableName: string,
  pk: string,
  skPrefix: string,
): Promise<Record<string, unknown>[]> {
  const items: Record<string, unknown>[] = [];
  const seenCursors = new Set<string>();
  let exclusiveStartKey: Readonly<Record<string, unknown>> | undefined;

  do {
    const page = await client.query({
      TableName: tableName,
      KeyConditionExpression: '#pk = :pk AND begins_with(#sk, :skPrefix)',
      ExpressionAttributeNames: {
        '#pk': 'pk',
        '#sk': 'sk',
      },
      ExpressionAttributeValues: {
        ':pk': pk,
        ':skPrefix': skPrefix,
      },
      ...(exclusiveStartKey ? { ExclusiveStartKey: exclusiveStartKey } : {}),
    });

    if (page.Items) {
      items.push(...page.Items);
    }
    exclusiveStartKey = validateNextCursor(page.LastEvaluatedKey, pk, skPrefix, seenCursors);
  } while (exclusiveStartKey !== undefined);

  return items;
}

/**
 * Adaptateur DynamoDB minimal du dépôt `TaskRecurrenceRepository` pour la table `Tasks` (`pk`, `sk`).
 * - Partitionne strictement chaque écriture et lecture par `(organizationId, farmId)`.
 * - Écrit les occurrences de façon conditionnelle sous clé stable (`attribute_not_exists`) sans écrasement.
 * - Ne convertit que `ConditionalCheckFailedException` en `'already_exists'` et propage toutes les autres erreurs.
 */
export function createDynamoDbTaskRecurrenceRepository(
  options: DynamoDbTaskRecurrenceRepositoryOptions,
): TaskRecurrenceRepository {
  const tableName = options.tableName.trim();
  if (tableName.length === 0) {
    throw new Error('Nom de table DynamoDB requis pour le dépôt de récurrence.');
  }

  return {
    async listSeries(organizationId: string, farmId: string): Promise<TaskSeries[]> {
      const expectedOrg = UuidSchema.parse(organizationId);
      const expectedFarm = UuidSchema.parse(farmId);
      const expectedPk = farmPartitionKey(expectedOrg, expectedFarm);
      const rawItems = await queryByPrefix(options.client, tableName, expectedPk, SERIES_SORT_KEY_PREFIX);

      const series: TaskSeries[] = [];
      for (const item of rawItems) {
        const parsed = TaskSeriesSchema.safeParse(stripStorageKeys(item));
        if (!parsed.success) {
          throw new Error('Enregistrement DynamoDB de série récurrente invalide.');
        }
        if (parsed.data.organizationId !== expectedOrg || parsed.data.farmId !== expectedFarm) {
          throw new Error('Enregistrement DynamoDB hors périmètre entreprise ou ferme.');
        }
        assertItemMatchesStorageKey(item, expectedPk, seriesSortKey(parsed.data.id));
        series.push(parsed.data);
      }

      return series.sort((a, b) => a.id.localeCompare(b.id));
    },

    async listTasks(organizationId: string, farmId: string): Promise<Task[]> {
      const expectedOrg = UuidSchema.parse(organizationId);
      const expectedFarm = UuidSchema.parse(farmId);
      const expectedPk = farmPartitionKey(expectedOrg, expectedFarm);
      const rawItems = await queryByPrefix(options.client, tableName, expectedPk, TASK_SORT_KEY_PREFIX);

      const tasks: Task[] = [];
      for (const item of rawItems) {
        const parsed = TaskSchema.safeParse(stripStorageKeys(item));
        if (!parsed.success) {
          throw new Error('Enregistrement DynamoDB de tâche invalide.');
        }
        if (parsed.data.organizationId !== expectedOrg || parsed.data.farmId !== expectedFarm) {
          throw new Error('Enregistrement DynamoDB hors périmètre entreprise ou ferme.');
        }
        assertItemMatchesStorageKey(item, expectedPk, taskSortKey(parsed.data.id));
        tasks.push(parsed.data);
      }

      return tasks.sort((a, b) => a.localDate.localeCompare(b.localDate) || a.id.localeCompare(b.id));
    },

    async createTaskIfAbsent(task: Task): Promise<ConditionalCreateResult> {
      const validated = TaskSchema.parse(task);
      const item = serializeTaskItem(validated);

      try {
        await options.client.putItem({
          TableName: tableName,
          Item: item,
          ConditionExpression: CREATE_IF_ABSENT_CONDITION,
        });
        return 'created';
      } catch (error) {
        if (isConditionalCheckFailedError(error)) {
          return 'already_exists';
        }
        throw error;
      }
    },
  };
}
