import { jsonResponse } from '../../shared/http.js';
import type { Route } from '../../shared/router.js';
import type { OrganizationRepository } from './model.js';

export function organizationRoutes(repository: OrganizationRepository): Route[] {
  return [
    {
      method: 'GET',
      path: '/v1/me/organizations',
      auth: true,
      async handler({ identity, request }) {
        const memberships = await repository.listActiveMembershipsForUser(identity.userId);
        const items = [];
        for (const membership of memberships) {
          const organization = await repository.getOrganization(membership.organizationId);
          if (organization) {
            items.push({ organization, roles: membership.roles, permissions: membership.permissions });
          }
        }
        items.sort((a, b) => a.organization.name.localeCompare(b.organization.name, 'fr'));
        return jsonResponse(200, { items }, request.requestId);
      },
    },
  ];
}
