import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { LivestockRepository } from './model.js';

export function livestockRoutes(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  livestock: LivestockRepository,
): Route[] {
  return [
    farmListRoute({
      path: '/animal-batches',
      organizations,
      farms,
      list: (organizationId, farmId) => livestock.listBatches(organizationId, farmId),
    }),
  ];
}
