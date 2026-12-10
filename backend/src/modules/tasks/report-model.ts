import { createHash } from 'node:crypto';
import { z } from 'zod';
import { TimestampSchema, UuidSchema } from '../../shared/schemas.js';

export const TASK_REPORT_COMMENT_MAX_LENGTH = 2000;
export const TASK_REPORT_QUANTITY_MAX_LENGTH = 200;
export const TASK_REPORT_REVIEW_NOTE_MAX_LENGTH = 2000;
export const TASK_REPORT_MAX_PHOTOS = 5;
export const TASK_REPORT_MAX_PHOTO_BYTES = 10 * 1024 * 1024;
export const IDEMPOTENCY_KEY_MAX_LENGTH = 128;
export const TASK_REPORT_IDEMPOTENCY_TTL_SECONDS = 24 * 60 * 60;

export const ALLOWED_PHOTO_MIME_TYPES = ['image/jpeg', 'image/png'] as const;

export const IdempotencyKeySchema = z
  .string()
  .trim()
  .min(1, 'En-tête Idempotency-Key obligatoire.')
  .max(IDEMPOTENCY_KEY_MAX_LENGTH, `Maximum ${IDEMPOTENCY_KEY_MAX_LENGTH} caractères.`)
  .regex(/^[A-Za-z0-9._:-]+$/, 'Caractères autorisés : lettres, chiffres, ., _, : et -.');

const SafeFileNameSchema = z
  .string()
  .trim()
  .min(1, 'Le nom du fichier photo est obligatoire.')
  .max(255, 'Maximum 255 caractères.')
  .refine((value) => !value.includes('/') && !value.includes('\\') && !value.includes('..'), {
    message: 'Le nom du fichier ne peut pas contenir de séparateur de chemin.',
  });

export const TaskReportPhotoInputSchema = z.strictObject({
  id: UuidSchema,
  fileName: SafeFileNameSchema,
  mimeType: z.enum(ALLOWED_PHOTO_MIME_TYPES),
  sizeBytes: z.number().int().min(1).max(TASK_REPORT_MAX_PHOTO_BYTES),
});
export type TaskReportPhotoInput = z.infer<typeof TaskReportPhotoInputSchema>;

const ReportCommentSchema = z
  .string()
  .refine((value) => [...value].length <= TASK_REPORT_COMMENT_MAX_LENGTH, {
    message: `Maximum ${TASK_REPORT_COMMENT_MAX_LENGTH} caractères.`,
  });

const ReportQuantitySchema = z
  .string()
  .refine((value) => [...value].length <= TASK_REPORT_QUANTITY_MAX_LENGTH, {
    message: `Maximum ${TASK_REPORT_QUANTITY_MAX_LENGTH} caractères.`,
  });

export const CreateTaskReportInputSchema = z
  .strictObject({
    comment: ReportCommentSchema,
    quantityNote: ReportQuantitySchema.nullable().optional(),
    photos: z.array(TaskReportPhotoInputSchema).max(TASK_REPORT_MAX_PHOTOS).default([]),
  })
  .superRefine((value, ctx) => {
    if (value.comment.trim().length === 0 && value.photos.length === 0) {
      ctx.addIssue({
        code: 'custom',
        path: ['comment'],
        message: 'Saisissez un compte rendu ou joignez au moins une photo.',
      });
    }
    const seen = new Set<string>();
    for (let i = 0; i < value.photos.length; i += 1) {
      const photo = value.photos[i];
      if (!photo) continue;
      if (seen.has(photo.id)) {
        ctx.addIssue({
          code: 'custom',
          path: ['photos', i, 'id'],
          message: 'Identifiant de photo en double dans la même soumission.',
        });
      }
      seen.add(photo.id);
    }
  });
export type CreateTaskReportInput = z.infer<typeof CreateTaskReportInputSchema>;

export const TaskReportPhotoSchema = z.strictObject({
  id: UuidSchema,
  storageKey: z.string().min(1),
  fileName: z.string().min(1),
  mimeType: z.enum(ALLOWED_PHOTO_MIME_TYPES),
  sizeBytes: z.number().int().min(1).max(TASK_REPORT_MAX_PHOTO_BYTES),
  status: z.enum(['pending_upload', 'ready', 'rejected']),
});
export type TaskReportPhoto = z.infer<typeof TaskReportPhotoSchema>;

const ReviewNoteSchema = z
  .string()
  .refine((value) => [...value].length <= TASK_REPORT_REVIEW_NOTE_MAX_LENGTH, {
    message: `Maximum ${TASK_REPORT_REVIEW_NOTE_MAX_LENGTH} caractères.`,
  });

export const ReviewTaskReportInputSchema = z
  .strictObject({
    decision: z.enum(['validated', 'rejected']),
    reviewNote: ReviewNoteSchema.nullable().optional(),
  })
  .superRefine((value, ctx) => {
    const trimmed = value.reviewNote?.trim() ?? '';
    if (value.decision === 'rejected' && trimmed.length === 0) {
      ctx.addIssue({
        code: 'custom',
        path: ['reviewNote'],
        message: 'Un motif est obligatoire pour demander une correction.',
      });
    }
  });
export type ReviewTaskReportInput = z.infer<typeof ReviewTaskReportInputSchema>;
export type TaskReportReviewDecision = ReviewTaskReportInput['decision'];

export const TaskReportSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
  authorUserId: UuidSchema,
  comment: z.string(),
  quantityNote: z.string().nullable(),
  photos: z.array(TaskReportPhotoSchema),
  validationStatus: z.enum(['submitted', 'validated', 'rejected']),
  submittedAt: TimestampSchema,
  reviewedByUserId: UuidSchema.nullable(),
  reviewedAt: TimestampSchema.nullable(),
  reviewNote: ReviewNoteSchema.nullable(),
});
export type TaskReport = z.infer<typeof TaskReportSchema>;

/**
 * Clé objet S3 privée choisie exclusivement côté serveur sous le préfixe de l'entreprise,
 * de la ferme et de la tâche. Jamais fournie par le client, jamais publique.
 */
export function buildPhotoStorageKey(
  organizationId: string,
  farmId: string,
  taskId: string,
  photoId: string,
): string {
  const org = UuidSchema.parse(organizationId);
  const farm = UuidSchema.parse(farmId);
  const task = UuidSchema.parse(taskId);
  const photo = UuidSchema.parse(photoId);
  return `org/${org}/farms/${farm}/tasks/${task}/attachments/${photo}`;
}

/** Identifiant UUID déterministe (forme v5) du compte rendu d'une tâche donnée. */
export function deterministicReportId(organizationId: string, farmId: string, taskId: string): string {
  const hash = createHash('sha256')
    .update(`fianakams:task-report:${organizationId}:${farmId}:${taskId}`)
    .digest();
  const bytes = Uint8Array.from(hash.subarray(0, 16));
  bytes[6] = ((bytes[6] as number) & 0x0f) | 0x50;
  bytes[8] = ((bytes[8] as number) & 0x3f) | 0x80;
  const hex = Buffer.from(bytes).toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

/** Normalise `quantityNote` : chaîne vide ou blanche ramenée à `null`. */
export function normalizeQuantityNote(value: string | null | undefined): string | null {
  if (value === undefined || value === null) return null;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
}

/** Normalise `reviewNote` : chaîne vide ou blanche ramenée à `null`. */
export function normalizeReviewNote(value: string | null | undefined): string | null {
  if (value === undefined || value === null) return null;
  const trimmed = value.trim();
  return trimmed.length === 0 ? null : trimmed;
}

/** Empreinte SHA-256 canonique du corps de soumission pour détecter un conflit sur `Idempotency-Key`. */
export function computeReportPayloadFingerprint(
  organizationId: string,
  farmId: string,
  taskId: string,
  input: CreateTaskReportInput,
): string {
  const canonical = JSON.stringify({
    organizationId,
    farmId,
    taskId,
    comment: input.comment,
    quantityNote: normalizeQuantityNote(input.quantityNote),
    photos: input.photos.map((p) => ({
      id: p.id,
      fileName: p.fileName,
      mimeType: p.mimeType,
      sizeBytes: p.sizeBytes,
    })),
  });
  return createHash('sha256').update(canonical).digest('hex');
}

export interface SubmitTaskReportCommand {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly userId: string;
  readonly idempotencyKey: string;
  readonly payloadFingerprint: string;
  readonly report: TaskReport;
  readonly expiresAtEpochSeconds: number;
}

export interface ConfirmTaskReportPhotoCommand {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly photoId: string;
  readonly userId: string;
}

export interface ReviewTaskReportCommand {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly reviewerUserId: string;
  readonly decision: TaskReportReviewDecision;
  readonly reviewNote: string | null;
  readonly reviewedAt: string;
}

export type SubmitTaskReportResult =
  | { readonly kind: 'created'; readonly report: TaskReport }
  | { readonly kind: 'replayed'; readonly report: TaskReport };

export interface TaskReportsRepository {
  findReportByTask(organizationId: string, farmId: string, taskId: string): Promise<TaskReport | null>;
  submitReport(command: SubmitTaskReportCommand): Promise<SubmitTaskReportResult>;
  confirmPhotoUpload(command: ConfirmTaskReportPhotoCommand): Promise<TaskReportPhoto>;
  reviewReport(command: ReviewTaskReportCommand): Promise<TaskReport>;
}
