import type { Task } from '../../modules/tasks/model.js';
import {
  TASK_REPORT_MAX_REVISIONS,
  TaskReportSchema,
  archiveRejectedReportRevision,
  collectHistoricalPhotoIds,
  type ConfirmTaskReportPhotoCommand,
  type ReviewTaskReportCommand,
  type SubmitTaskReportCommand,
  type SubmitTaskReportResult,
  type TaskReport,
  type TaskReportPhoto,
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
      const existing = reportsByTask.get(key);
      let stored: TaskReport;

      if (command.previousRevision === null) {
        if (task.status === 'submitted' || existing !== undefined) {
          throw errors.conflict('Un compte rendu a déjà été soumis pour cette tâche.');
        }
        stored = structuredClone(validatedReport);
      } else {
        if (existing === undefined) {
          throw errors.conflict('La révision ciblée est introuvable ou obsolète.');
        }
        if (existing.validationStatus !== 'rejected' || task.status !== 'in_progress') {
          throw errors.conflict('Seul un compte rendu retourné pour correction peut être renvoyé.');
        }
        if (existing.revision !== command.previousRevision) {
          throw errors.conflict('La révision ciblée est obsolète. Rechargez le compte rendu.');
        }
        if (existing.revision >= TASK_REPORT_MAX_REVISIONS) {
          throw errors.businessRule(
            `Nombre maximal de révisions atteint (${TASK_REPORT_MAX_REVISIONS}) pour ce compte rendu.`,
          );
        }
        const historicalPhotoIds = collectHistoricalPhotoIds(existing);
        if (validatedReport.photos.some((p) => historicalPhotoIds.has(p.id))) {
          throw errors.validation({
            photos: [
              'Un identifiant de photo déjà utilisé dans une révision précédente ne peut pas être réutilisé.',
            ],
          });
        }
        const archived = archiveRejectedReportRevision(existing);
        stored = structuredClone(
          TaskReportSchema.parse({
            ...validatedReport,
            revision: existing.revision + 1,
            previousRevisions: [...existing.previousRevisions, archived],
          }),
        );
      }

      reportsByTask.set(key, stored);
      idempotency.set(scopedIdempKey, {
        payloadFingerprint: command.payloadFingerprint,
        report: stored,
      });
      tasks[taskIndex] = { ...task, status: 'submitted' };

      return { kind: 'created', report: structuredClone(stored) };
    },

    async confirmPhotoUpload(command: ConfirmTaskReportPhotoCommand): Promise<TaskReportPhoto> {
      const task = tasks.find(
        (t) =>
          t.organizationId === command.organizationId &&
          t.farmId === command.farmId &&
          t.id === command.taskId,
      );
      if (!task) {
        throw errors.notFound();
      }
      if (task.assigneeUserId !== command.userId) {
        throw errors.forbidden(
          'Seule la personne assignée à la tâche peut confirmer le transfert de cette photo.',
        );
      }

      const key = taskKey(command.organizationId, command.farmId, command.taskId);
      const report = reportsByTask.get(key);
      if (!report) {
        throw errors.notFound();
      }
      if (report.validationStatus !== 'submitted') {
        throw errors.conflict('Impossible de confirmer une photo sur un compte rendu déjà examiné.');
      }
      const photoIndex = report.photos.findIndex((p) => p.id === command.photoId);
      if (photoIndex === -1) {
        throw errors.notFound();
      }
      const photo = report.photos[photoIndex];
      if (!photo) {
        throw errors.notFound();
      }
      if (photo.status === 'ready') {
        return structuredClone(photo);
      }
      if (photo.status === 'rejected') {
        throw errors.businessRule('Impossible de confirmer une pièce jointe déjà rejetée.');
      }

      const updatedPhoto: TaskReportPhoto = { ...photo, status: 'ready' };
      const updatedPhotos = report.photos.map((p, i) => (i === photoIndex ? updatedPhoto : p));
      reportsByTask.set(key, { ...report, photos: updatedPhotos });
      return structuredClone(updatedPhoto);
    },

    async reviewReport(command: ReviewTaskReportCommand): Promise<TaskReport> {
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

      const key = taskKey(command.organizationId, command.farmId, command.taskId);
      const report = reportsByTask.get(key);
      if (!report) {
        throw errors.notFound();
      }

      if (report.revision !== command.expectedRevision) {
        throw errors.conflict(
          'Ce compte rendu a été mis à jour vers une nouvelle révision. Rechargez-le avant de décider.',
        );
      }

      if (report.validationStatus !== 'submitted' || task.status !== 'submitted') {
        throw errors.conflict('Une décision a déjà été enregistrée sur ce compte rendu.');
      }

      if (
        command.decision === 'rejected' &&
        (!command.reviewNote || command.reviewNote.trim().length === 0)
      ) {
        throw errors.validation({
          reviewNote: ['Un motif est obligatoire pour demander une correction.'],
        });
      }

      if (command.decision === 'validated' && report.photos.some((p) => p.status !== 'ready')) {
        throw errors.businessRule(
          'Impossible de valider ce compte rendu tant que toutes les photos ne sont pas confirmées.',
        );
      }

      const updatedReport = TaskReportSchema.parse({
        ...report,
        validationStatus: command.decision,
        reviewedByUserId: command.reviewerUserId,
        reviewedAt: command.reviewedAt,
        reviewNote: command.reviewNote,
      });

      // Mise à jour atomique en mémoire du compte rendu et du statut de la tâche.
      reportsByTask.set(key, structuredClone(updatedReport));
      tasks[taskIndex] = {
        ...task,
        status: command.decision === 'validated' ? 'done' : 'in_progress',
      };

      return structuredClone(updatedReport);
    },
  };
}
