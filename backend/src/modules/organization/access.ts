import { errors } from '../../shared/errors.js';
import type { Identity } from '../../shared/http.js';
import type { Membership, OrganizationRepository } from './model.js';

/**
 * Vérifie l'appartenance courante côté serveur. Une entreprise inconnue et une
 * entreprise dont l'utilisateur n'est pas membre répondent toutes deux 404.
 */
export async function requireMembership(
  repository: OrganizationRepository,
  identity: Identity,
  organizationId: string,
): Promise<Membership> {
  const membership = await repository.findActiveMembership(organizationId, identity.userId);
  if (!membership) throw errors.notFound();
  return membership;
}
