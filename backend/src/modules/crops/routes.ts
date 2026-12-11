import { z } from 'zod';
import { errors } from '../../shared/errors.js';
import { jsonResponse } from '../../shared/http.js';
import { farmListRoute } from '../../shared/list-route.js';
import { paginate, parsePageQuery } from '../../shared/pagination.js';
import type { Route } from '../../shared/router.js';
import { UuidSchema } from '../../shared/schemas.js';
import { parseOrThrow } from '../../shared/validation.js';
import { canManageFarm, requireFarmAccess } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import { IdempotencyKeySchema } from '../tasks/report-model.js';
import { CloseCropCycleBodySchema, OpenCropCycleBodySchema, type CropsRepository } from './model.js';

const PlotPathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  plotId: UuidSchema,
});

const CyclePathParamsSchema = z.object({
  organizationId: UuidSchema,
  farmId: UuidSchema,
  plotId: UuidSchema,
  cycleId: UuidSchema,
});

function requireIdempotencyKey(headers: Readonly<Record<string, string | undefined>>): string {
  const raw = headers['idempotency-key'];
  if (typeof raw !== 'string') {
    throw errors.validation({ 'Idempotency-Key': ['En-tête Idempotency-Key requis.'] });
  }
  return parseOrThrow(IdempotencyKeySchema, raw);
}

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
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/plots/{plotId}/cycles',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, plotId } = parseOrThrow(PlotPathParamsSchema, params);
        const page = parsePageQuery(request.query);
        await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        if (!crops.listPlotCycles) {
          throw errors.notImplemented('La gestion des cycles culturaux est disponible en API locale.');
        }
        const plot = (await crops.listPlots(organizationId, farmId)).find((p) => p.id === plotId);
        if (!plot) throw errors.notFound();
        const cycles = await crops.listPlotCycles(organizationId, farmId, plotId);
        return jsonResponse(200, paginate(cycles, page), request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/plots/{plotId}/cycles',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, plotId } = parseOrThrow(PlotPathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        if (!canManageFarm(context.access)) {
          throw errors.forbidden('Seuls les responsables de la ferme peuvent ouvrir un cycle cultural.');
        }
        if (!crops.openPlotCycle) {
          throw errors.notImplemented('La gestion des cycles culturaux est disponible en API locale.');
        }
        const idempotencyKey = requireIdempotencyKey(request.headers);
        const input = parseOrThrow(OpenCropCycleBodySchema, request.body);
        if (input.plannedEndDate !== null && input.plannedEndDate < input.plannedStartDate) {
          throw errors.validation({
            plannedEndDate: ['La date de fin prévue ne peut pas précéder la date de début prévue.'],
          });
        }
        if (
          input.actualStartDate !== null &&
          input.plannedEndDate !== null &&
          input.plannedEndDate < input.actualStartDate
        ) {
          throw errors.validation({
            plannedEndDate: ['La date de fin prévue ne peut pas précéder la date de début réelle.'],
          });
        }
        const result = await crops.openPlotCycle({
          organizationId,
          farmId,
          plotId,
          actorUserId: context.membership.userId,
          idempotencyKey,
          species: input.species,
          variety: input.variety,
          plannedStartDate: input.plannedStartDate,
          actualStartDate: input.actualStartDate,
          plannedEndDate: input.plannedEndDate,
        });
        return jsonResponse(result.created ? 201 : 200, result.cycle, request.requestId);
      },
    },
    {
      method: 'POST',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/plots/{plotId}/cycles/{cycleId}/close',
      auth: true,
      async handler({ request, params, identity }) {
        const { organizationId, farmId, plotId, cycleId } = parseOrThrow(CyclePathParamsSchema, params);
        const context = await requireFarmAccess(organizations, farms, identity, organizationId, farmId);
        if (!canManageFarm(context.access)) {
          throw errors.forbidden('Seuls les responsables de la ferme peuvent clôturer un cycle cultural.');
        }
        if (!crops.closePlotCycle) {
          throw errors.notImplemented('La gestion des cycles culturaux est disponible en API locale.');
        }
        const idempotencyKey = requireIdempotencyKey(request.headers);
        const input = parseOrThrow(CloseCropCycleBodySchema, request.body);
        const closed = await crops.closePlotCycle({
          organizationId,
          farmId,
          plotId,
          cycleId,
          actorUserId: context.membership.userId,
          idempotencyKey,
          actualEndDate: input.actualEndDate,
        });
        return jsonResponse(200, closed, request.requestId);
      },
    },
  ];
}
