import { TaskSchema, type Task } from '../../modules/tasks/model.js';
import { TaskSeriesSchema, type TaskSeries } from '../../modules/tasks/recurrence.js';
import type {
  ConditionalCreateResult,
  TaskRecurrenceRepository,
} from '../../modules/tasks/recurrence-service.js';

export interface MemoryTaskRecurrenceOptions {
  readonly initialSeries?: readonly TaskSeries[];
  readonly initialTasks?: readonly Task[];
  /**
   * Hook optionnel réservé aux tests locaux pour entrelacer deux exécutions asynchrones juste avant
   * la section critique de création conditionnelle.
   */
  readonly beforeConditionalCreate?: (task: Task) => Promise<void>;
}

function taskKey(organizationId: string, farmId: string, taskId: string): string {
  return `${organizationId}:${farmId}:${taskId}`;
}

/**
 * Adaptateur mémoire local pour tester le service de récurrence sans AWS ni DynamoDB.
 * La section critique de `createTaskIfAbsent` est atomique en mémoire mono-processus ; cela ne
 * remplace pas la validation d'une vraie écriture conditionnelle DynamoDB distribuée.
 */
export function createMemoryTaskRecurrenceRepository(
  options: MemoryTaskRecurrenceOptions = {},
): TaskRecurrenceRepository {
  const seriesStore: TaskSeries[] = (options.initialSeries ?? []).map((series) =>
    structuredClone(TaskSeriesSchema.parse(series)),
  );
  const tasksByKey = new Map<string, Task>();

  for (const task of options.initialTasks ?? []) {
    const validated = TaskSchema.parse(task);
    const key = taskKey(validated.organizationId, validated.farmId, validated.id);
    if (tasksByKey.has(key)) {
      throw new Error(`Tâche initiale dupliquée pour la clé ${key}.`);
    }
    tasksByKey.set(key, structuredClone(validated));
  }

  return {
    async listSeries(organizationId: string, farmId: string): Promise<TaskSeries[]> {
      return seriesStore
        .filter((series) => series.organizationId === organizationId && series.farmId === farmId)
        .sort((a, b) => a.id.localeCompare(b.id))
        .map((series) => structuredClone(series));
    },

    async listTasks(organizationId: string, farmId: string): Promise<Task[]> {
      return [...tasksByKey.values()]
        .filter((task) => task.organizationId === organizationId && task.farmId === farmId)
        .sort((a, b) => a.localDate.localeCompare(b.localDate) || a.id.localeCompare(b.id))
        .map((task) => structuredClone(task));
    },

    async createTaskIfAbsent(task: Task): Promise<ConditionalCreateResult> {
      const validated = TaskSchema.parse(task);
      if (options.beforeConditionalCreate) {
        await options.beforeConditionalCreate(structuredClone(validated));
      }

      // Section critique synchrone : vérification et insertion sans aucun `await` intermédiaire.
      const key = taskKey(validated.organizationId, validated.farmId, validated.id);
      if (tasksByKey.has(key)) {
        return 'already_exists';
      }
      tasksByKey.set(key, structuredClone(validated));
      return 'created';
    },
  };
}
