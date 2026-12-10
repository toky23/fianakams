import type { Task } from '../../modules/tasks/model.js';
import {
  TaskReportSchema,
  type SubmitTaskReportCommand,
  type SubmitTaskReportResult,
  type TaskReport,
  type TaskReportsRepository,
} from '../../modules/tasks/report-model.js';
import { errors } from '../../shared/errors.js';

interface IdempotencyEntry {
  readonly payloadFingerprint: string;
  readonly report: TaskReport;
}

/**
 * Adaptateur mémoire des comptes rendus de tâche pour le mode local et les tests.
 * Partage la copie mutable de `tasks` avec le dépôt de tâches afin que la soumission
 * fasse passer la tâche à l'état `submitted` de manière cohérente.
 */
export function createMemoryTaskReportsRepository(tasks: Task[]): TaskReportsRepository {
  const reportsByTask = new Map<string, TaskReport>();
  const idempotency = new Map<string, IdempotencyEntry>();

  const taskKey = (organizationId: string, farmId: string, taskId: string) =>
    `${organizationId}\u0000${farmId}\u0000${taskId}`;
  const idempKey = (organizationId: string, userId: string, key: string) =>
    `${organizationId}\u0000${userId}\u0000task_report_submit\u0000${key}`;

  return {
    async findReportByTask(organizationId, farmId, taskId) {
      const existing = reportsByTask.get(taskKey(organizationId, farmId, taskId));
      return existing ? structuredClone(existing) : null;
    },

    async submitReport(command: SubmitTaskReportCommand): Promise<SubmitTaskReportResult> {
      const validatedReport = TaskReportSchema.parse(command.report);

      // Vérifie toujours existence et assignation actuelle AVANT tout replay d'idempotence.
      const taskIndex = tasks.findIndex(
        (t) =>
          t.organizationId === command.organizationId &&
          t.farmId === command.farmId &&
          t.id === command.taskId,
      );
      if (taskIndex === -1) {
        throw errors.notFound();
      }
      const task = tasks[taskIndex];
      if (!task) {
        throw errors.notFound();
      }
      if (task.assigneeUserId !== command.userId) {
        throw errors.forbidden('Seule la personne assignée à la tâche peut soumettre son compte rendu.');
      }

      const scopedIdempKey = idempKey(command.organizationId, command.userId, command.idempotencyKey);
      const previous = idempotency.get(scopedIdempKey);
      if (previous !== undefined) {
        if (previous.payloadFingerprint !== command.payloadFingerprint) {
          throw errors.conflict('Cette clé d’idempotence a déjà été utilisée avec un autre contenu.');
        }
        return { kind: 'replayed', report: structuredClone(previous.report) };
      }

      if (task.status === 'done' || task.status === 'cancelled') {
        throw errors.businessRule(
          'Impossible de soumettre un compte rendu sur une tâche déjà terminée ou annulée.',
        );
      }

      const key = taskKey(command.organizationId, command.farmId, command.taskId);
      if (task.status === 'submitted' || reportsByTask.has(key)) {
        throw errors.conflict('Un compte rendu a déjà été soumis pour cette tâche.');
      }

      const stored = structuredClone(validatedReport);
      reportsByTask.set(key, stored);
      idempotency.set(scopedIdempKey, {
        payloadFingerprint: command.payloadFingerprint,
        report: stored,
      });
      tasks[taskIndex] = { ...task, status: 'submitted' };

      return { kind: 'created', report: structuredClone(stored) };
    },
  };
}
