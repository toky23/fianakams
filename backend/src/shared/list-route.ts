import { type FarmContext, requireFarmAccess } from '../modules/farms/access.js';
import type { FarmsRepository } from '../modules/farms/model.js';
import { requireMembership } from '../modules/organization/access.js';
import type { Membership, OrganizationRepository } from '../modules/organization/model.js';
import { jsonResponse } from './http.js';
import { paginate, parsePageQuery } from './pagination.js';
import type { Route } from './router.js';
import { FarmParamsSchema, OrganizationIdParamsSchema } from './schemas.js';
import { parseOrThrow } from './validation.js';

/** Route de liste paginée limitée à une entreprise dont l'appelant est membre actif. */
export function organizationListRoute<T>(options: {
  path: string;
  organizations: OrganizationRepository;
  list: (organizationId: string, membership: Membership) => Promise<T[]>;
}): Route {
  return {
    method: 'GET',
    path: `/v1/organizations/{organizationId}${options.path}`,
    auth: true,
    async handler({ identity, params, request }) {
      const { organizationId } = parseOrThrow(OrganizationIdParamsSchema, params);
      const page = parsePageQuery(request.query);
      const membership = await requireMembership(options.organizations, identity, organizationId);
      const items = await options.list(organizationId, membership);
      return jsonResponse(200, paginate(items, page), request.requestId);
    },
  };
}

/** Route de liste paginée limitée à une ferme accessible ; le filtre ferme est appliqué côté serveur. */
export function farmListRoute<T>(options: {
  path: string;
  organizations: OrganizationRepository;
  farms: FarmsRepository;
  list: (organizationId: string, farmId: string, context: FarmContext) => Promise<T[]>;
}): Route {
  return {
    method: 'GET',
    path: `/v1/organizations/{organizationId}/farms/{farmId}${options.path}`,
    auth: true,
    async handler({ identity, params, request }) {
      const { organizationId, farmId } = parseOrThrow(FarmParamsSchema, params);
      const page = parsePageQuery(request.query);
      const context = await requireFarmAccess(
        options.organizations,
        options.farms,
        identity,
        organizationId,
        farmId,
      );
      const items = await options.list(organizationId, farmId, context);
      return jsonResponse(200, paginate(items, page), request.requestId);
    },
  };
}
