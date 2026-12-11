import { z } from 'zod';
import { errors } from '../../shared/errors.js';
import { jsonResponse } from '../../shared/http.js';
import { organizationListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { UuidSchema } from '../../shared/schemas.js';
import { parseOrThrow } from '../../shared/validation.js';
import { canManageFarm, resolveAccessibleFarms } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import { requireMembership } from '../organization/access.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { NotificationsRepository } from './model.js';

const NotificationPathParamsSchema = z.object({
  organizationId: UuidSchema,
  notificationId: UuidSchema,
});

export function notificationsRoutes(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  notifications: NotificationsRepository,
): Route[] {
  return [
    organizationListRoute({
      path: '/notifications',
      organizations,
      async list(organizationId, membership) {
        const accesses = await resolveAccessibleFarms(farms, membership);
        const farmIds = new Set(accesses.map((a) => a.farm.id));
        const managedFarmIds = new Set(accesses.filter(canManageFarm).map((a) => a.farm.id));
        const items = await notifications.listForRecipient(organizationId, membership.userId);
        return items.filter((n) => {
          if (n.kind === 'task_issue') {
            return (
              typeof n.farmId === 'string' &&
              n.farmId.length > 0 &&
              typeof n.taskId === 'string' &&
              n.taskId.length > 0 &&
              farmIds.has(n.farmId) &&
              managedFarmIds.has(n.farmId)
            );
          }
          if (n.farmId === null) return true;
          return farmIds.has(n.farmId);
        });
      },
    }),
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/notifications/{notificationId}/read',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, notificationId } = parseOrThrow(NotificationPathParamsSchema, params);
        const membership = await requireMembership(organizations, identity, organizationId);
        if (!notifications.markAsRead) {
          throw errors.notImplemented('Le marquage lu/non lu n’est disponible qu’en mode API locale.');
        }
        const accesses = await resolveAccessibleFarms(farms, membership);
        const farmIds = new Set(accesses.map((a) => a.farm.id));
        const managedFarmIds = new Set(accesses.filter(canManageFarm).map((a) => a.farm.id));
        const updated = await notifications.markAsRead(
          organizationId,
          membership.userId,
          notificationId,
          farmIds,
          managedFarmIds,
        );
        return jsonResponse(200, updated, request.requestId);
      },
    },
  ];
}
