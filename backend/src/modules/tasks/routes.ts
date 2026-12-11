import { z } from 'zod';
import { jsonResponse } from '../../shared/http.js';
import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { UuidSchema } from '../../shared/schemas.js';
import { AppError, errors } from '../../shared/errors.js';
import { parseOrThrow } from '../../shared/validation.js';
import {
  type FarmContext,
  canManageFarm,
  requireFarmAccess,
  resolveAccessibleFarms,
} from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { NotificationsRepository } from '../notifications/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import {
  ATTACHMENT_URL_TTL_SECONDS,
  assertStoredAttachmentMatchesMetadata,
  unavailableAttachmentStorage,
  type AttachmentStorage,
} from './attachment-storage.js';
import type { Task, TasksRepository } from './model.js';
import {
  CreateTaskIssueBodySchema,
  UpdateTaskIssueStatusBodySchema,
  normalizeIssueNote,
  type TaskIssuesRepository,
} from './issue-model.js';
import {
  CreateTaskReportInputSchema,
  IdempotencyKeySchema,
  ReviewTaskReportInputSchema,
  TASK_REPORT_IDEMPOTENCY_TTL_SECONDS,
  TASK_REPORT_MAX_REVISIONS,
  buildPhotoStorageKey,
  computeReportPayloadFingerprint,
  deterministicReportId,
  normalizeQuantityNote,
  normalizeReviewNote,
  type TaskReport,
  type TaskReportPhoto,
  type TaskReportsRepository,
} from './report-model.js';

const TaskPathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
});

const TaskPhotoPathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
  photoId: UuidSchema,
});

const TaskIssuePathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
  issueId: UuidSchema,
});

const DownloadPhotoQuerySchema = z.object({
  revision: z
    .string()
    .regex(/^[1-9]\d*$/, 'Numéro de révision invalide.')
    .transform((value) => Number.parseInt(value, 10))
    .refine((value) => value >= 1 && value <= TASK_REPORT_MAX_REVISIONS, {
      message: `La révision doit être comprise entre 1 et ${TASK_REPORT_MAX_REVISIONS}.`,
    })
    .optional(),
});

const IdempotencyHeaderSchema = z.object({
  idempotencyKey: IdempotencyKeySchema,
});

/**
 * Projection de réponse : `notes` n'est exposé qu'au responsable de la ferme ou au responsable désigné de la
 * tâche. Pour toute autre tâche de la ferme, la clé est absente (aucun autre champ n'est masqué). Aucune aide
 * n'est modélisée ici : seule la règle conservatrice s'applique. Les objets du dépôt ne sont pas modifiés.
 */
export function projectTaskNotes(task: Task, context: FarmContext): Task {
  if (task.notes === undefined) return task;
  if (canManageFarm(context.access) || context.membership.userId === task.assigneeUserId) return task;
  return Object.fromEntries(Object.entries(task).filter(([key]) => key !== 'notes')) as Task;
}

export function tasksRoutes(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  tasks: TasksRepository,
  taskReports: TaskReportsRepository,
  now: () => Date = () => new Date(),
  attachments: AttachmentStorage = unavailableAttachmentStorage,
  taskIssues?: TaskIssuesRepository,
  notifications?: NotificationsRepository,
): Route[] {
  function requireTaskIssuesRepository(): TaskIssuesRepository {
    if (!taskIssues) {
      throw errors.notImplemented(
        'Le suivi des signalements de tâches n’est disponible qu’en mode API locale.',
      );
    }
    return taskIssues;
  }
  async function requireReportAndPhoto(
    organizationId: string,
    farmId: string,
    taskId: string,
    photoId: string,
  ): Promise<{ report: TaskReport; photo: TaskReportPhoto }> {
    const report = await taskReports.findReportByTask(organizationId, farmId, taskId);
    if (!report) throw errors.notFound();
    const photo = report.photos.find((item) => item.id === photoId);
    if (!photo) throw errors.notFound();
    return { report, photo };
  }

  return [
    farmListRoute({
      path: '/tasks',
      organizations,
      farms,
      list: async (organizationId, farmId, context) => {
        const list = await tasks.listTasks(organizationId, farmId);
        const isManager = canManageFarm(context.access);
        let blockingCounts: ReadonlyMap<string, number> = new Map<string, number>();
        if (taskIssues) {
          try {
            blockingCounts = await taskIssues.countOpenBlockingIssuesByTask(
              organizationId,
              farmId,
              isManager ? undefined : { authorUserId: context.membership.userId },
            );
          } catch (error) {
            if (!(error instanceof AppError && error.code === 'NOT_IMPLEMENTED')) {
              throw error;
            }
          }
        }
        return list.map((task) => {
          const projected = projectTaskNotes(task, context);
          const canSeeBlockingAggregate = isManager || context.membership.userId === task.assigneeUserId;
          const openBlockingIssuesCount = canSeeBlockingAggregate ? (blockingCounts.get(task.id) ?? 0) : 0;
          if (openBlockingIssuesCount === 0) return projected;
          return {
            ...projected,
            openBlockingIssuesCount,
            hasBlockingIssue: true,
          };
        });
      },
    }),
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId } = parseOrThrow(TaskPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const { idempotencyKey } = parseOrThrow(IdempotencyHeaderSchema, {
          idempotencyKey: request.headers['idempotency-key'],
        });
        const input = parseOrThrow(CreateTaskReportInputSchema, request.body);

        const submittedAt = now();
        const previousRevision = input.previousRevision ?? null;
        if (previousRevision !== null && previousRevision >= TASK_REPORT_MAX_REVISIONS) {
          throw errors.businessRule(
            `Nombre maximal de révisions atteint (${TASK_REPORT_MAX_REVISIONS}) pour ce compte rendu.`,
          );
        }
        const nextRevision = previousRevision === null ? 1 : previousRevision + 1;
        const report = {
          id: deterministicReportId(organizationId, farmId, taskId, nextRevision),
          revision: nextRevision,
          organizationId,
          farmId,
          taskId,
          authorUserId: context.membership.userId,
          comment: input.comment,
          quantityNote: normalizeQuantityNote(input.quantityNote),
          photos: input.photos.map((photo) => ({
            id: photo.id,
            storageKey: buildPhotoStorageKey(organizationId, farmId, taskId, photo.id, nextRevision),
            fileName: photo.fileName,
            mimeType: photo.mimeType,
            sizeBytes: photo.sizeBytes,
            status: 'pending_upload' as const,
          })),
          validationStatus: 'submitted' as const,
          submittedAt: submittedAt.toISOString(),
          reviewedByUserId: null,
          reviewedAt: null,
          reviewNote: null,
          previousRevisions: [],
        };

        const result = await taskReports.submitReport({
          organizationId,
          farmId,
          taskId,
          userId: context.membership.userId,
          idempotencyKey,
          payloadFingerprint: computeReportPayloadFingerprint(organizationId, farmId, taskId, input),
          previousRevision,
          report,
          expiresAtEpochSeconds:
            Math.floor(submittedAt.getTime() / 1000) + TASK_REPORT_IDEMPOTENCY_TTL_SECONDS,
        });

        return jsonResponse(result.kind === 'created' ? 201 : 200, result.report, request.requestId);
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId } = parseOrThrow(TaskPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (!canManageFarm(context.access) && context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden(
            'Seuls le responsable de la ferme et la personne assignée peuvent consulter ce compte rendu.',
          );
        }
        const report = await taskReports.findReportByTask(organizationId, farmId, taskId);
        return jsonResponse(200, { items: report ? [report] : [] }, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports/review',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId } = parseOrThrow(TaskPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        if (!canManageFarm(context.access)) {
          throw errors.forbidden(
            'Seul le responsable autorisé de la ferme peut valider un compte rendu ou demander une correction.',
          );
        }
        const input = parseOrThrow(ReviewTaskReportInputSchema, request.body);
        const reviewed = await taskReports.reviewReport({
          organizationId,
          farmId,
          taskId,
          reviewerUserId: context.membership.userId,
          decision: input.decision,
          reviewNote: normalizeReviewNote(input.reviewNote),
          reviewedAt: now().toISOString(),
          expectedRevision: input.revision ?? 1,
        });
        return jsonResponse(200, reviewed, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports/attachments/{photoId}/upload-url',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId, photoId } = parseOrThrow(TaskPhotoPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden(
            'Seule la personne assignée à la tâche peut transférer une photo de compte rendu.',
          );
        }
        const { report, photo } = await requireReportAndPhoto(organizationId, farmId, taskId, photoId);
        if (report.validationStatus !== 'submitted') {
          throw errors.conflict('Impossible de transférer une photo sur un compte rendu déjà examiné.');
        }
        if (photo.status === 'ready') {
          return jsonResponse(200, { photo, upload: null }, request.requestId);
        }
        if (photo.status === 'rejected') {
          throw errors.businessRule('Impossible de transférer une pièce jointe déjà rejetée.');
        }
        const upload = await attachments.createUploadGrant({
          storageKey: photo.storageKey,
          contentType: photo.mimeType,
          sizeBytes: photo.sizeBytes,
          now: now(),
          expiresInSeconds: ATTACHMENT_URL_TTL_SECONDS,
        });
        return jsonResponse(200, { photo, upload }, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports/attachments/{photoId}/confirm',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId, photoId } = parseOrThrow(TaskPhotoPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden(
            'Seule la personne assignée à la tâche peut confirmer le transfert de cette photo.',
          );
        }
        const { report, photo } = await requireReportAndPhoto(organizationId, farmId, taskId, photoId);
        if (report.validationStatus !== 'submitted') {
          throw errors.conflict('Impossible de confirmer une photo sur un compte rendu déjà examiné.');
        }
        if (photo.status === 'ready') {
          return jsonResponse(200, photo, request.requestId);
        }
        if (photo.status === 'rejected') {
          throw errors.businessRule('Impossible de confirmer une pièce jointe déjà rejetée.');
        }
        const inspection = await attachments.inspectObject(photo.storageKey);
        assertStoredAttachmentMatchesMetadata(photo, inspection);
        const confirmed = await taskReports.confirmPhotoUpload({
          organizationId,
          farmId,
          taskId,
          photoId,
          userId: context.membership.userId,
        });
        return jsonResponse(200, confirmed, request.requestId);
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/reports/attachments/{photoId}/download-url',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId, photoId } = parseOrThrow(TaskPhotoPathParamsSchema, params);
        const { revision: expectedRevision } = parseOrThrow(DownloadPhotoQuerySchema, {
          revision: request.query.revision,
        });
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (!canManageFarm(context.access) && context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden(
            'Seuls le responsable de la ferme et la personne assignée peuvent consulter cette photo.',
          );
        }
        const report = await taskReports.findReportByTask(organizationId, farmId, taskId);
        if (!report) throw errors.notFound();
        if (expectedRevision !== undefined && report.revision !== expectedRevision) {
          throw errors.conflict(
            'Ce compte rendu a été mis à jour vers une nouvelle révision. Rechargez-le avant de consulter ses photos.',
          );
        }
        const photo = report.photos.find((item) => item.id === photoId);
        if (!photo) throw errors.notFound();
        if (photo.status !== 'ready') {
          throw errors.conflict('La pièce jointe photo n’est pas encore prête pour la consultation.');
        }
        const inspection = await attachments.inspectObject(photo.storageKey);
        if (!inspection) {
          throw errors.notFound();
        }
        const download = await attachments.createDownloadGrant({
          storageKey: photo.storageKey,
          fileName: photo.fileName,
          contentType: photo.mimeType,
          now: now(),
          expiresInSeconds: ATTACHMENT_URL_TTL_SECONDS,
        });
        return jsonResponse(200, { photo, download }, request.requestId);
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/issues',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId } = parseOrThrow(TaskPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        const isManager = canManageFarm(context.access);
        if (!isManager && context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden(
            'Seuls le responsable de la ferme et la personne assignée peuvent consulter les signalements de cette tâche.',
          );
        }
        const allItems = await requireTaskIssuesRepository().listIssuesForTask(
          organizationId,
          farmId,
          taskId,
        );
        const items = isManager
          ? allItems
          : allItems.filter((issue) => issue.authorUserId === context.membership.userId);
        return jsonResponse(200, { items, nextCursor: null }, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/issues',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId } = parseOrThrow(TaskPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (context.membership.userId !== task.assigneeUserId) {
          throw errors.forbidden('Seule la personne assignée à la tâche peut signaler un souci.');
        }
        const { idempotencyKey } = parseOrThrow(IdempotencyHeaderSchema, {
          idempotencyKey: request.headers['idempotency-key'],
        });
        const input = parseOrThrow(CreateTaskIssueBodySchema, request.body);
        const result = await requireTaskIssuesRepository().createIssue({
          organizationId,
          farmId,
          taskId,
          authorUserId: context.membership.userId,
          idempotencyKey,
          description: input.description,
          severity: input.severity,
          isBlocking: input.isBlocking,
          createdAt: now().toISOString(),
          allowCreate: task.status !== 'done' && task.status !== 'cancelled',
        });
        if (notifications?.createTaskIssueAlerts && organizations.listActiveMembershipsForOrganization) {
          const memberships = await organizations.listActiveMembershipsForOrganization(organizationId);
          const recipientUserIds: string[] = [];
          for (const member of memberships) {
            const accesses = await resolveAccessibleFarms(farms, member);
            const farmAccess = accesses.find((a) => a.farm.id === farmId);
            if (farmAccess && canManageFarm(farmAccess)) {
              recipientUserIds.push(member.userId);
            }
          }
          if (recipientUserIds.length > 0) {
            await notifications.createTaskIssueAlerts({
              organizationId,
              farmId,
              taskId,
              issueId: result.issue.id,
              recipientUserIds,
              title: result.issue.isBlocking
                ? 'Souci bloquant signalé sur une tâche'
                : 'Souci signalé sur une tâche',
              createdAt: result.issue.createdAt,
            });
          }
        }
        return jsonResponse(result.created ? 201 : 200, result.issue, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/tasks/{taskId}/issues/{issueId}/status',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, taskId, issueId } = parseOrThrow(TaskIssuePathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        const task = (await tasks.listTasks(organizationId, farmId)).find((t) => t.id === taskId);
        if (!task) throw errors.notFound();
        if (!canManageFarm(context.access)) {
          throw errors.forbidden(
            'Seul le responsable autorisé de la ferme peut traiter ou résoudre un signalement.',
          );
        }
        const input = parseOrThrow(UpdateTaskIssueStatusBodySchema, request.body);
        const updated = await requireTaskIssuesRepository().updateIssueStatus({
          organizationId,
          farmId,
          taskId,
          issueId,
          status: input.status,
          changedByUserId: context.membership.userId,
          changedAt: now().toISOString(),
          note: normalizeIssueNote(input.note),
        });
        return jsonResponse(200, updated, request.requestId);
      },
    },
  ];
}
