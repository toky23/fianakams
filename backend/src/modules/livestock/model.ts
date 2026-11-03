import { z } from 'zod';
import { LocalDateSchema, UuidSchema } from '../../shared/schemas.js';

export const AnimalBatchSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  name: z.string().min(1),
  species: z.enum(['chicken', 'pig']),
  building: z.string().min(1),
  entryDate: LocalDateSchema,
  initialCount: z.number().int().min(0),
  currentCount: z.number().int().min(0),
  status: z.enum(['active', 'closed']),
});
export type AnimalBatch = z.infer<typeof AnimalBatchSchema>;

export interface LivestockRepository {
  /** Lots d'une ferme, ordre stable : nom puis identifiant. */
  listBatches(organizationId: string, farmId: string): Promise<AnimalBatch[]>;
}
