import { z } from 'zod';
import { TimestampSchema, UuidSchema } from '../../shared/schemas.js';

export const RoleSchema = z.enum(['admin', 'family_member', 'operations_manager', 'employee']);
export type Role = z.infer<typeof RoleSchema>;

export const OrganizationSchema = z.strictObject({
  id: UuidSchema,
  name: z.string().min(1),
  currencyCode: z.string().regex(/^[A-Z]{3}$/),
  currencyDecimals: z.number().int().min(0).max(4),
  timezone: z.string().min(1),
  isFictitious: z.boolean(),
  createdAt: TimestampSchema,
  updatedAt: TimestampSchema,
  createdBy: UuidSchema,
  version: z.number().int().min(1),
});
export type Organization = z.infer<typeof OrganizationSchema>;

/**
 * Permissions explicites au niveau de l'entreprise :
 * - `farms.all` : accès à toutes les fermes, sans affectation individuelle ;
 * - `farms.consolidated` : vue « Toutes les fermes », limitée aux fermes accessibles ;
 * - `finance.organization` : objets financiers centraux (apports, frais généraux, comptes partagés) ;
 * - `acquisition.*` : dossiers d'acquisition foncière, chaque droit étant séparé
 *   (`central` couvre les dossiers de portée entreprise, sans ferme de destination).
 */
export const OrganizationPermissionSchema = z.enum([
  'farms.all',
  'farms.consolidated',
  'finance.organization',
  'acquisition.read',
  'acquisition.manage',
  'acquisition.central',
  'acquisition.finance.read',
  'acquisition.documents.read',
]);
export type OrganizationPermission = z.infer<typeof OrganizationPermissionSchema>;

export const MembershipSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  userId: UuidSchema,
  roles: z.array(RoleSchema).min(1),
  permissions: z.array(OrganizationPermissionSchema),
  status: z.enum(['active', 'disabled']),
});
export type Membership = z.infer<typeof MembershipSchema>;

export interface OrganizationRepository {
  listActiveMembershipsForUser(userId: string): Promise<Membership[]>;
  listActiveMembershipsForOrganization?(organizationId: string): Promise<Membership[]>;
  findActiveMembership(organizationId: string, userId: string): Promise<Membership | null>;
  getOrganization(organizationId: string): Promise<Organization | null>;
}
