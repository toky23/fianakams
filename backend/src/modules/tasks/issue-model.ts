import { z } from 'zod';
import { TimestampSchema, UuidSchema } from '../../shared/schemas.js';

export const TASK_ISSUE_DESCRIPTION_MAX_LENGTH = 2000;
export const TASK_ISSUE_NOTE_MAX_LENGTH = 2000;

export const TaskIssueSeveritySchema = z.enum(['low', 'medium', 'high', 'critical']);
export type TaskIssueSeverity = z.infer<typeof TaskIssueSeveritySchema>;

export const TaskIssueStatusSchema = z.enum(['open', 'in_progress', 'resolved']);
export type TaskIssueStatus = z.infer<typeof TaskIssueStatusSchema>;

export const TaskIssueHistoryEntrySchema = z.object({
  status: TaskIssueStatusSchema,
  changedByUserId: UuidSchema,
  changedAt: TimestampSchema,
  note: z.string().trim().min(1).max(TASK_ISSUE_NOTE_MAX_LENGTH).nullable(),
});
export type TaskIssueHistoryEntry = z.infer<typeof TaskIssueHistoryEntrySchema>;

export const TaskIssueSchema = z.object({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  taskId: UuidSchema,
  authorUserId: UuidSchema,
  description: z.string().trim().min(1).max(TASK_ISSUE_DESCRIPTION_MAX_LENGTH),
  severity: TaskIssueSeveritySchema,
  isBlocking: z.boolean(),
  status: TaskIssueStatusSchema,
  createdAt: TimestampSchema,
  updatedAt: TimestampSchema,
  handledByUserId: UuidSchema.nullable(),
  resolvedAt: TimestampSchema.nullable(),
  history: z.array(TaskIssueHistoryEntrySchema).min(1),
});
export type TaskIssue = z.infer<typeof TaskIssueSchema>;

export const CreateTaskIssueBodySchema = z
  .object({
    description: z.string().trim().min(1).max(TASK_ISSUE_DESCRIPTION_MAX_LENGTH),
    severity: TaskIssueSeveritySchema,
    isBlocking: z.boolean(),
  })
  .strict();
export type CreateTaskIssueBody = z.infer<typeof CreateTaskIssueBodySchema>;

export const UpdateTaskIssueStatusBodySchema = z
  .object({
    status: z.enum(['in_progress', 'resolved']),
    note: z.string().max(TASK_ISSUE_NOTE_MAX_LENGTH).nullable().optional(),
  })
  .strict();
export type UpdateTaskIssueStatusBody = z.infer<typeof UpdateTaskIssueStatusBodySchema>;

export function normalizeIssueNote(note: string | null | undefined): string | null {
  if (note === undefined || note === null) return null;
  const trimmed = note.trim();
  return trimmed.length === 0 ? null : trimmed;
}

export interface CreateTaskIssueInput {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly authorUserId: string;
  readonly idempotencyKey: string;
  readonly description: string;
  readonly severity: TaskIssueSeverity;
  readonly isBlocking: boolean;
  readonly createdAt: string;
  readonly allowCreate: boolean;
}

export interface UpdateTaskIssueStatusInput {
  readonly organizationId: string;
  readonly farmId: string;
  readonly taskId: string;
  readonly issueId: string;
  readonly status: 'in_progress' | 'resolved';
  readonly changedByUserId: string;
  readonly changedAt: string;
  readonly note: string | null;
}

export interface TaskIssuesRepository {
  listIssuesForTask(organizationId: string, farmId: string, taskId: string): Promise<readonly TaskIssue[]>;
  countOpenBlockingIssuesByTask(
    organizationId: string,
    farmId: string,
    options?: { readonly authorUserId?: string },
  ): Promise<ReadonlyMap<string, number>>;
  createIssue(input: CreateTaskIssueInput): Promise<{ issue: TaskIssue; created: boolean }>;
  updateIssueStatus(input: UpdateTaskIssueStatusInput): Promise<TaskIssue>;
}
