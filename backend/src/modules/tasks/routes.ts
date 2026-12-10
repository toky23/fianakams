import { z } from 'zod';
import { jsonResponse } from '../../shared/http.js';
import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { UuidSchema } from '../../shared/schemas.js';
import { errors } from '../../shared/errors.js';
import { parseOrThrow } from '../../shared/validation.js';
import { type FarmContext, canManageFarm, requireFarmAccess } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { Task, TasksRepository } from './model.js';
import {
  CreateTaskReportInputSchema,
  IdempotencyKeySchema,
  TASK_REPORT_IDEMPOTENCY_TTL_SECONDS,
  buildPhotoStorageKey,
  computeReportPayloadFingerprint,
  deterministicReportId,
  normalizeQuantityNote,
  type TaskReportsRepository,
} from './report-model.js';

const TaskPathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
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
): Route[] {
  return [
    farmListRoute({
      path: '/tasks',
      organizations,
      farms,
      list: async (organizationId, farmId, context) =>
        (await tasks.listTasks(organizationId, farmId)).map((task) => projectTaskNotes(task, context)),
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
        const report = {
          id: deterministicReportId(organizationId, farmId, taskId),
          organizationId,
          farmId,
          taskId,
          authorUserId: context.membership.userId,
          comment: input.comment,
          quantityNote: normalizeQuantityNote(input.quantityNote),
          photos: input.photos.map((photo) => ({
            id: photo.id,
            storageKey: buildPhotoStorageKey(organizationId, farmId, taskId, photo.id),
            fileName: photo.fileName,
            mimeType: photo.mimeType,
            sizeBytes: photo.sizeBytes,
            status: 'pending_upload' as const,
          })),
          validationStatus: 'submitted' as const,
          submittedAt: submittedAt.toISOString(),
        };

        const result = await taskReports.submitReport({
          organizationId,
          farmId,
          taskId,
          userId: context.membership.userId,
          idempotencyKey,
          payloadFingerprint: computeReportPayloadFingerprint(organizationId, farmId, taskId, input),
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
  ];
}
