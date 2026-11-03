import { organizationListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { resolveAccessibleFarms } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { NotificationsRepository } from './model.js';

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
        const farmIds = new Set((await resolveAccessibleFarms(farms, membership)).map((a) => a.farm.id));
        const items = await notifications.listForRecipient(organizationId, membership.userId);
        return items.filter((n) => n.farmId === null || farmIds.has(n.farmId));
      },
    }),
  ];
}
