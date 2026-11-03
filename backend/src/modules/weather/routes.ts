import { z } from 'zod';
import { errors } from '../../shared/errors.js';
import { jsonResponse } from '../../shared/http.js';
import type { Route } from '../../shared/router.js';
import { FarmParamsSchema, UuidSchema } from '../../shared/schemas.js';
import { parseOrThrow } from '../../shared/validation.js';
import { requireFarmAccess } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import type { TasksRepository } from '../tasks/model.js';
import type { WeatherRulesRepository } from './model.js';
import type { WeatherProvider } from './provider.js';
import { evaluateWeatherRules, freshnessAt } from './rules.js';

const WeatherQuerySchema = z.object({ landId: UuidSchema.optional() });

export interface WeatherRouteDeps {
  readonly organizations: OrganizationRepository;
  readonly farms: FarmsRepository;
  readonly tasks: TasksRepository;
  readonly rules: WeatherRulesRepository;
  readonly provider: WeatherProvider;
  readonly now: () => Date;
}

export function weatherRoutes(deps: WeatherRouteDeps): Route[] {
  return [
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/farms/{farmId}/weather',
      auth: true,
      async handler({ identity, params, request }) {
        const { organizationId, farmId } = parseOrThrow(FarmParamsSchema, params);
        const { landId } = parseOrThrow(WeatherQuerySchema, request.query);
        const { access } = await requireFarmAccess(
          deps.organizations,
          deps.farms,
          identity,
          organizationId,
          farmId,
        );
        const farm = access.farm;

        let land = null;
        if (landId) {
          land = (await deps.farms.listLands(organizationId, farmId)).find((l) => l.id === landId) ?? null;
          if (!land) throw errors.notFound();
        }
        const point = land?.location ?? farm.location;
        const location = point && {
          latitude: point.latitude,
          longitude: point.longitude,
          isExample: point.isExample,
          source: land?.location ? ('land' as const) : ('farm' as const),
        };
        const now = deps.now();
        const base = { farmId, landId: land?.id ?? null, location, evaluatedAt: now.toISOString() };

        if (!point) {
          return jsonResponse(
            200,
            {
              ...base,
              availability: 'no_coordinates',
              freshness: null,
              message: 'Aucune coordonnée n’est renseignée pour ce site.',
              snapshot: null,
              suggestions: [],
            },
            request.requestId,
          );
        }

        const result = await deps.provider.fetch(
          {
            latitude: point.latitude,
            longitude: point.longitude,
            timezone: farm.timezone,
            farmId,
            landId: land?.id ?? null,
          },
          now,
        );
        if (!result.ok) {
          return jsonResponse(
            200,
            {
              ...base,
              availability: result.reason,
              freshness: null,
              message: result.message,
              snapshot: null,
              suggestions: [],
            },
            request.requestId,
          );
        }

        const [rules, tasks] = await Promise.all([
          deps.rules.listRules(organizationId, farmId),
          deps.tasks.listTasks(organizationId, farmId),
        ]);
        return jsonResponse(
          200,
          {
            ...base,
            availability: 'available',
            freshness: freshnessAt(result.snapshot, now),
            message: null,
            snapshot: result.snapshot,
            suggestions: evaluateWeatherRules({ farmId, rules, snapshot: result.snapshot, tasks, now }),
          },
          request.requestId,
        );
      },
    },
  ];
}
