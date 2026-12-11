import { z } from 'zod';
import { TimestampSchema, UuidSchema } from '../../shared/schemas.js';

export const NotificationSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  /** `null` pour une notification d'entreprise, sans ferme. */
  farmId: UuidSchema.nullable(),
  recipientUserId: UuidSchema,
  title: z.string().min(1),
  createdAt: TimestampSchema,
  read: z.boolean(),
  /** Identifiant de la tâche concernée (facultatif, présent pour les alertes de signalement). */
  taskId: UuidSchema.optional(),
  /** Catégorie interne facultative (absente pour les notifications génériques/démo). */
  kind: z.literal('task_issue').optional(),
});
export type Notification = z.infer<typeof NotificationSchema>;

export interface CreateTaskIssueAlertsInput {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly issueId: string;
  readonly recipientUserIds: readonly string[];
  readonly title: string;
  readonly createdAt: string;
}

export interface NotificationsRepository {
  /** Ordre stable : plus récentes d'abord puis identifiant. */
  listForRecipient(organizationId: string, recipientUserId: string): Promise<Notification[]>;
  /** Crée une alerte interne unique par destinataire autorisé (idempotent par `issueId` + `recipientUserId`). */
  createTaskIssueAlerts?(input: CreateTaskIssueAlertsInput): Promise<void>;
  /** Marque une notification comme lue pour son destinataire. */
  markAsRead?(
    organizationId: string,
    recipientUserId: string,
    notificationId: string,
    accessibleFarmIds: ReadonlySet<string>,
    managedFarmIds: ReadonlySet<string>,
  ): Promise<Notification>;
}
