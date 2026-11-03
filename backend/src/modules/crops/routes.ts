import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { CropsRepository } from './model.js';

export function cropsRoutes(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  crops: CropsRepository,
): Route[] {
  return [
    farmListRoute({
      path: '/plots',
      organizations,
      farms,
      list: (organizationId, farmId) => crops.listPlots(organizationId, farmId),
    }),
  ];
}
