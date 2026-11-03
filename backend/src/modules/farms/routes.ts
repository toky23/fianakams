import { formatDecimal, sumDecimals } from '../../shared/decimal.js';
import { errors } from '../../shared/errors.js';
import { jsonResponse } from '../../shared/http.js';
import { farmListRoute } from '../../shared/list-route.js';
import type { Route } from '../../shared/router.js';
import { FarmParamsSchema, OrganizationIdParamsSchema } from '../../shared/schemas.js';
import { parseOrThrow } from '../../shared/validation.js';
import type { CropsRepository } from '../crops/model.js';
import type { LivestockRepository } from '../livestock/model.js';
import { requireMembership } from '../organization/access.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { TasksRepository } from '../tasks/model.js';
import {
  canConsolidate,
  canManageFarm,
  type FarmAccess,
  requireFarmAccess,
  resolveAccessibleFarms,
} from './access.js';
import type { FarmsRepository } from './model.js';
import { summarizeLandSurface } from './surface.js';

export interface FarmsRouteDeps {
  readonly organizations: OrganizationRepository;
  readonly farms: FarmsRepository;
  readonly crops: CropsRepository;
  readonly livestock: LivestockRepository;
  readonly tasks: TasksRepository;
}

const OPEN_TASK_STATUSES = new Set(['todo', 'in_progress', 'submitted']);

function myFarm(access: FarmAccess) {
  return {
    farm: access.farm,
    access: {
      roles: access.roles,
      financeAccess: access.financeAccess,
      viaOrganization: access.viaOrganization,
    },
  };
}

export function farmsRoutes(deps: FarmsRouteDeps): Route[] {
  const { organizations, farms, crops, livestock, tasks } = deps;
  return [
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms',
      auth: true,
      async handler({ identity, params, request }) {
        const { organizationId } = parseOrThrow(OrganizationIdParamsSchema, params);
        const membership = await requireMembership(organizations, identity, organizationId);
        const accessible = await resolveAccessibleFarms(farms, membership);
        return jsonResponse(
          200,
          { items: accessible.map(myFarm), canConsolidate: canConsolidate(membership) },
          request.requestId,
        );
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}',
      auth: true,
      async handler({ identity, params, request }) {
        const { organizationId, farmId } = parseOrThrow(FarmParamsSchema, params);
        const { access } = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        return jsonResponse(200, myFarm(access), request.requestId);
      },
    },
    farmListRoute({
      path: '/lands',
      organizations,
      farms,
      async list(organizationId, farmId) {
        const [lands, plots] = await Promise.all([
          farms.listLands(organizationId, farmId),
          crops.listPlots(organizationId, farmId),
        ]);
        return lands.map((land) => {
          const landPlots = plots.filter((p) => p.landId === land.id && p.status === 'active');
          return {
            ...land,
            plotCount: landPlots.length,
            ...summarizeLandSurface(
              land,
              landPlots.map((p) => p.surfaceHa),
            ),
          };
        });
      },
    }),
    farmListRoute({
      path: '/members',
      organizations,
      farms,
      async list(organizationId, farmId, { access }) {
        if (!canManageFarm(access)) {
          throw errors.forbidden('Seuls les responsables de cette ferme consultent ses affectations.');
        }
        const members = await farms.listMembers(organizationId, farmId);
        return members
          .filter((m) => m.assignment.status === 'active')
          .map((m) => ({
            assignmentId: m.assignment.id,
            userId: m.userId,
            displayName: m.displayName,
            organizationRoles: m.organizationRoles,
            farmRoles: m.assignment.roles,
            financeAccess: m.assignment.financeAccess,
          }));
      },
    }),
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/consolidated/overview',
      auth: true,
      async handler({ identity, params, request }) {
        const { organizationId } = parseOrThrow(OrganizationIdParamsSchema, params);
        const membership = await requireMembership(organizations, identity, organizationId);
        if (!canConsolidate(membership)) {
          throw errors.forbidden('La vue consolidée n’est pas autorisée pour ce compte.');
        }
        const included = await resolveAccessibleFarms(farms, membership);
        const perFarm = await Promise.all(
          included.map(async ({ farm }) => {
            const [lands, plots, batches, farmTasks] = await Promise.all([
              farms.listLands(organizationId, farm.id),
              crops.listPlots(organizationId, farm.id),
              livestock.listBatches(organizationId, farm.id),
              tasks.listTasks(organizationId, farm.id),
            ]);
            return {
              landSurfaces: lands.filter((l) => l.status === 'active').map((l) => l.surfaceHa),
              plotSurfaces: plots.filter((p) => p.status === 'active').map((p) => p.surfaceHa),
              openTasks: farmTasks.filter((t) => OPEN_TASK_STATUSES.has(t.status)).length,
              batches: batches.filter((b) => b.status === 'active'),
            };
          }),
        );
        const animals = { chicken: 0, pig: 0 };
        for (const farm of perFarm) for (const b of farm.batches) animals[b.species] += b.currentCount;
        return jsonResponse(
          200,
          {
            includedFarms: included.map(({ farm }) => ({ id: farm.id, name: farm.name })),
            landSurfaceHa: formatDecimal(sumDecimals(perFarm.flatMap((f) => f.landSurfaces))),
            plotSurfaceHa: formatDecimal(sumDecimals(perFarm.flatMap((f) => f.plotSurfaces))),
            openTaskCount: perFarm.reduce((n, f) => n + f.openTasks, 0),
            animals,
          },
          request.requestId,
        );
      },
    },
  ];
}
