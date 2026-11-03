import { z } from 'zod';
import { GeoPointSchema, HectaresSchema, UuidSchema } from '../../shared/schemas.js';
import type { Role } from '../organization/model.js';

export const ActivitySchema = z.enum(['crops', 'poultry', 'pigs']);
export type Activity = z.infer<typeof ActivitySchema>;

export const FarmSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  name: z.string().min(1),
  region: z.string().min(1),
  commune: z.string().min(1),
  location: GeoPointSchema.nullable(),
  timezone: z.string().min(1),
  activities: z.array(ActivitySchema),
  status: z.enum(['active', 'archived']),
  isFictitious: z.boolean(),
});
export type Farm = z.infer<typeof FarmSchema>;

export const LandSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  name: z.string().min(1),
  surfaceHa: HectaresSchema,
  uses: z.array(z.enum(['crops', 'livestock'])).min(1),
  /** Emplacement propre d'un terrain éloigné ; sinon celui de la ferme. */
  location: GeoPointSchema.nullable(),
  status: z.enum(['active', 'archived']),
});
export type Land = z.infer<typeof LandSchema>;

export const FarmRoleSchema = z.enum(['manager', 'worker', 'viewer']);
export type FarmRole = z.infer<typeof FarmRoleSchema>;

/** Le droit d'exploitation n'accorde jamais le droit financier : il est porté à part. */
export const FinanceAccessSchema = z.enum(['none', 'view', 'manage']);
export type FinanceAccess = z.infer<typeof FinanceAccessSchema>;

export const FarmAssignmentSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  membershipId: UuidSchema,
  farmId: UuidSchema,
  roles: z.array(FarmRoleSchema).min(1),
  financeAccess: FinanceAccessSchema,
  status: z.enum(['active', 'revoked']),
});
export type FarmAssignment = z.infer<typeof FarmAssignmentSchema>;

export interface FarmMember {
  readonly assignment: FarmAssignment;
  readonly userId: string;
  readonly displayName: string;
  readonly organizationRoles: readonly Role[];
}

export interface FarmsRepository {
  /** Fermes de l'entreprise, ordre stable : nom puis identifiant. */
  listFarms(organizationId: string): Promise<Farm[]>;
  listAssignmentsForMembership(membershipId: string): Promise<FarmAssignment[]>;
  listMembers(organizationId: string, farmId: string): Promise<FarmMember[]>;
  listLands(organizationId: string, farmId: string): Promise<Land[]>;
}
