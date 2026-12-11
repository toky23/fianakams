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
  actualEndDate: LocalDateSchema.nullable().optional().default(null),
  status: z.enum(['planned', 'active', 'closed']),
});
export type CropCycle = z.infer<typeof CropCycleSchema>;

export const OpenCropCycleBodySchema = z.strictObject({
  species: z.string().trim().min(1, 'Espèce requise.').max(120, '120 caractères maximum.'),
  variety: z.string().trim().max(120, '120 caractères maximum.').optional().default(''),
  plannedStartDate: LocalDateSchema,
  actualStartDate: LocalDateSchema.nullable().optional().default(null),
  plannedEndDate: LocalDateSchema.nullable().optional().default(null),
});
export type OpenCropCycleBody = z.infer<typeof OpenCropCycleBodySchema>;

export const CloseCropCycleBodySchema = z.strictObject({
  actualEndDate: LocalDateSchema,
});
export type CloseCropCycleBody = z.infer<typeof CloseCropCycleBodySchema>;

export interface OpenCropCycleInput {
  readonly organizationId: string;
  readonly farmId: string;
  readonly plotId: string;
  readonly actorUserId: string;
  readonly idempotencyKey: string;
  readonly species: string;
  readonly variety: string;
  readonly plannedStartDate: string;
  readonly actualStartDate: string | null;
  readonly plannedEndDate: string | null;
}

export interface OpenCropCycleResult {
  readonly cycle: CropCycle;
  readonly created: boolean;
}

export interface CloseCropCycleInput {
  readonly organizationId: string;
  readonly farmId: string;
  readonly plotId: string;
  readonly cycleId: string;
  readonly actorUserId: string;
  readonly idempotencyKey: string;
  readonly actualEndDate: string;
}

export interface CropsRepository {
  /** Parcelles d'une ferme, ordre stable : nom puis identifiant. */
  listPlots(organizationId: string, farmId: string): Promise<Plot[]>;
  /** Cycles culturaux d'une parcelle : actif en premier, puis du plus récent au plus ancien. */
  listPlotCycles?(organizationId: string, farmId: string, plotId: string): Promise<CropCycle[]>;
  /** Ouvre un cycle actif sur la parcelle en garantissant l'unicité et l'idempotence. */
  openPlotCycle?(input: OpenCropCycleInput): Promise<OpenCropCycleResult>;
  /** Clôture un cycle actif sur la parcelle avec contrôle de date et idempotence. */
  closePlotCycle?(input: CloseCropCycleInput): Promise<CropCycle>;
}
