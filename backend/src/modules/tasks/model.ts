import { z } from 'zod';
import { LocalDateSchema, UuidSchema } from '../../shared/schemas.js';
import { ActivitySchema } from '../farms/model.js';

export const TaskSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  activity: ActivitySchema.nullable(),
  title: z.string().min(1),
  assigneeUserId: UuidSchema,
  localDate: LocalDateSchema,
  priority: z.enum(['low', 'normal', 'high']),
  status: z.enum(['todo', 'in_progress', 'submitted', 'done', 'cancelled']),
});
export type Task = z.infer<typeof TaskSchema>;

export interface TasksRepository {
  /** Tâches d'une ferme, ordre stable : date locale puis identifiant. */
  listTasks(organizationId: string, farmId: string): Promise<Task[]>;
}
