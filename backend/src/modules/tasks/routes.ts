import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { type FarmContext, canManageFarm } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { Task, TasksRepository } from './model.js';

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
): Route[] {
  return [
    farmListRoute({
      path: '/tasks',
      organizations,
      farms,
      list: async (organizationId, farmId, context) =>
        (await tasks.listTasks(organizationId, farmId)).map((task) => projectTaskNotes(task, context)),
    }),
  ];
}
