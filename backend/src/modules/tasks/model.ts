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

/** Longueur maximale, en caractères Unicode, des consignes complémentaires (`notes`) d'une tâche. */
export const TASK_NOTES_MAX_LENGTH = 2000;

/**
 * Consignes complémentaires : texte facultatif lu tel quel (jamais réécrit). La longueur compte des points de
 * code Unicode, comme `maxLength` d'OpenAPI, et non des unités UTF-16 : les deux validations restent alignées
 * pour les caractères hors plan de base (émojis).
 */
const TaskNotesSchema = z.string().refine((value) => [...value].length <= TASK_NOTES_MAX_LENGTH, {
  message: `Maximum ${TASK_NOTES_MAX_LENGTH} caractères.`,
});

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
  notes: TaskNotesSchema.optional(),
});
export type Task = z.infer<typeof TaskSchema>;

export interface TasksRepository {
  /** Tâches d'une ferme, ordre stable : date locale puis identifiant. */
  listTasks(organizationId: string, farmId: string): Promise<Task[]>;
}
