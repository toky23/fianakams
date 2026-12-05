import { z } from 'zod';
import { LocalDateSchema, UuidSchema } from '../../shared/schemas.js';

/**
 * Activités admises sur une tâche : les neuf valeurs exactes lues en production. Schéma distinct de
 * `ActivitySchema` (fermes, météo), qui reste limité aux trois activités agricoles historiques.
 */
export const TaskActivitySchema = z.enum([
  'crops',
  'poultry',
  'pigs',
  'construction',
  'lodging',
  'rental',
  'event',
  'catering',
  'leisure',
]);
export type TaskActivity = z.infer<typeof TaskActivitySchema>;

export const TaskSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  activity: TaskActivitySchema.nullable(),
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
