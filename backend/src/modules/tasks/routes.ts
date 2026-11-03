import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { TasksRepository } from './model.js';

export function tasksRoutes(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  tasks: TasksRepository,
): Route[] {
  return [
    farmListRoute({
      path: '/tasks',
      organizations,
      farms,
      list: (organizationId, farmId) => tasks.listTasks(organizationId, farmId),
    }),
  ];
}
