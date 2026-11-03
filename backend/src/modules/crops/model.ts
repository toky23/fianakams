import { z } from 'zod';
import { HectaresSchema, LocalDateSchema, UuidSchema } from '../../shared/schemas.js';

export const PlotSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  landId: UuidSchema,
  name: z.string().min(1),
  surfaceHa: HectaresSchema,
  status: z.enum(['active', 'archived']),
  activeCycleId: UuidSchema.nullable(),
});
export type Plot = z.infer<typeof PlotSchema>;

export const CropCycleSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  plotId: UuidSchema,
  species: z.string().min(1),
  variety: z.string(),
  plannedStartDate: LocalDateSchema,
  actualStartDate: LocalDateSchema.nullable(),
  plannedEndDate: LocalDateSchema.nullable(),
  status: z.enum(['planned', 'active', 'closed']),
});
export type CropCycle = z.infer<typeof CropCycleSchema>;

export interface CropsRepository {
  /** Parcelles d'une ferme, ordre stable : nom puis identifiant. */
  listPlots(organizationId: string, farmId: string): Promise<Plot[]>;
}
