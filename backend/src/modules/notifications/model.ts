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
});
export type Notification = z.infer<typeof NotificationSchema>;

export interface NotificationsRepository {
  /** Ordre stable : plus récentes d'abord puis identifiant. */
  listForRecipient(organizationId: string, recipientUserId: string): Promise<Notification[]>;
}
