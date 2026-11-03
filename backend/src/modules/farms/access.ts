import { errors } from '../../shared/errors.js';
import type { Identity } from '../../shared/http.js';
import { requireMembership } from '../organization/access.js';
import type { Membership, OrganizationRepository } from '../organization/model.js';
import type { Farm, FarmRole, FarmsRepository, FinanceAccess } from './model.js';

export interface FarmAccess {
  readonly farm: Farm;
  readonly roles: readonly FarmRole[];
  readonly financeAccess: FinanceAccess;
  /** Accès hérité de la permission `farms.all` plutôt que d'une affectation. */
  readonly viaOrganization: boolean;
}

export interface FarmContext {
  readonly membership: Membership;
  readonly access: FarmAccess;
}

/**
 * Fermes actives accessibles : toutes avec `farms.all`, sinon uniquement celles
 * d'une affectation active. Une affectation révoquée ne donne plus rien.
 */
export async function resolveAccessibleFarms(
  farms: FarmsRepository,
  membership: Membership,
): Promise<FarmAccess[]> {
  const all = (await farms.listFarms(membership.organizationId)).filter((f) => f.status === 'active');
  if (membership.permissions.includes('farms.all')) {
    const financeAccess: FinanceAccess = membership.permissions.includes('finance.organization')
      ? 'manage'
      : 'none';
    return all.map((farm) => ({ farm, roles: ['manager'], financeAccess, viaOrganization: true }));
  }
  const assignments = (await farms.listAssignmentsForMembership(membership.id)).filter(
    (a) => a.status === 'active' && a.organizationId === membership.organizationId,
  );
  return all.flatMap((farm) => {
    const assignment = assignments.find((a) => a.farmId === farm.id);
    return assignment
      ? [{ farm, roles: assignment.roles, financeAccess: assignment.financeAccess, viaOrganization: false }]
      : [];
  });
}

/** Ferme inconnue, d'une autre entreprise ou non affectée : 404 uniforme. */
export async function requireFarmAccess(
  organizations: OrganizationRepository,
  farms: FarmsRepository,
  identity: Identity,
  organizationId: string,
  farmId: string,
): Promise<FarmContext> {
  const membership = await requireMembership(organizations, identity, organizationId);
  const access = (await resolveAccessibleFarms(farms, membership)).find((a) => a.farm.id === farmId);
  if (!access) throw errors.notFound();
  return { membership, access };
}

export function canConsolidate(membership: Membership): boolean {
  return membership.permissions.includes('farms.consolidated');
}

export function canManageFarm(access: FarmAccess): boolean {
  return access.roles.includes('manager');
}
