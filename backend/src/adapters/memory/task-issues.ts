import { randomUUID } from 'node:crypto';
import type {
  CreateTaskIssueInput,
  TaskIssue,
  TaskIssuesRepository,
  UpdateTaskIssueStatusInput,
} from '../../modules/tasks/issue-model.js';
import { errors } from '../../shared/errors.js';

interface IdempotencyRecord {
  readonly issueId: string;
  readonly fingerprint: string;
}

function cloneIssue(issue: TaskIssue): TaskIssue {
  return {
    ...issue,
    history: issue.history.map((entry) => ({ ...entry })),
  };
}

function buildFingerprint(input: CreateTaskIssueInput): string {
  return JSON.stringify({
    description: input.description,
    severity: input.severity,
    isBlocking: input.isBlocking,
  });
}

function taskScopeKey(organizationId: string, farmId: string, taskId: string): string {
  return `${organizationId}#${farmId}#${taskId}`;
}

export function createMemoryTaskIssuesRepository(): TaskIssuesRepository {
  const issuesByTask = new Map<string, TaskIssue[]>();
  const idempotency = new Map<string, IdempotencyRecord>();

  return {
    async listIssuesForTask(organizationId, farmId, taskId) {
      const list = issuesByTask.get(taskScopeKey(organizationId, farmId, taskId)) ?? [];
      return list
        .map(cloneIssue)
        .sort((a, b) => b.createdAt.localeCompare(a.createdAt) || a.id.localeCompare(b.id));
    },

    async countOpenBlockingIssuesByTask(organizationId, farmId, options) {
      const counts = new Map<string, number>();
      const prefix = `${organizationId}#${farmId}#`;
      const authorFilter = options?.authorUserId;
      for (const [key, list] of issuesByTask.entries()) {
        if (!key.startsWith(prefix)) continue;
        const blockingCount = list.filter(
          (item) =>
            item.isBlocking &&
            item.status !== 'resolved' &&
            (authorFilter === undefined || item.authorUserId === authorFilter),
        ).length;
        if (blockingCount > 0) {
          const taskId = key.slice(prefix.length);
          counts.set(taskId, blockingCount);
        }
      }
      return counts;
    },

    async createIssue(input: CreateTaskIssueInput) {
      const scope = taskScopeKey(input.organizationId, input.farmId, input.taskId);
      const idemKey = `${scope}#${input.authorUserId}#${input.idempotencyKey}`;
      const fingerprint = buildFingerprint(input);
      const existingRecord = idempotency.get(idemKey);
      if (existingRecord) {
        if (existingRecord.fingerprint !== fingerprint) {
          throw errors.conflict('Cette clé d’idempotence a déjà été utilisée avec un contenu différent.');
        }
        const existingIssue = (issuesByTask.get(scope) ?? []).find((i) => i.id === existingRecord.issueId);
        if (existingIssue) {
          return { issue: cloneIssue(existingIssue), created: false };
        }
      }

      if (!input.allowCreate) {
        throw errors.businessRule('Impossible de signaler un souci sur une tâche terminée ou annulée.');
      }

      const issue: TaskIssue = {
        id: randomUUID(),
        organizationId: input.organizationId,
        farmId: input.farmId,
        taskId: input.taskId,
        authorUserId: input.authorUserId,
        description: input.description,
        severity: input.severity,
        isBlocking: input.isBlocking,
        status: 'open',
        createdAt: input.createdAt,
        updatedAt: input.createdAt,
        handledByUserId: null,
        resolvedAt: null,
        history: [
          {
            status: 'open',
            changedByUserId: input.authorUserId,
            changedAt: input.createdAt,
            note: null,
          },
        ],
      };

      const list = issuesByTask.get(scope) ?? [];
      list.push(issue);
      issuesByTask.set(scope, list);
      idempotency.set(idemKey, { issueId: issue.id, fingerprint });
      return { issue: cloneIssue(issue), created: true };
    },

    async updateIssueStatus(input: UpdateTaskIssueStatusInput) {
      const scope = taskScopeKey(input.organizationId, input.farmId, input.taskId);
      const list = issuesByTask.get(scope);
      const index = list?.findIndex((item) => item.id === input.issueId) ?? -1;
      if (!list || index < 0) {
        throw errors.notFound();
      }
      const current = list[index];
      if (!current) {
        throw errors.notFound();
      }
      if (current.status === 'resolved') {
        throw errors.conflict('Ce signalement est déjà résolu et ne peut plus être modifié.');
      }
      if (current.status === input.status) {
        throw errors.conflict('Ce signalement est déjà dans cet état.');
      }

      const updated: TaskIssue = {
        ...current,
        status: input.status,
        updatedAt: input.changedAt,
        handledByUserId: input.changedByUserId,
        resolvedAt: input.status === 'resolved' ? input.changedAt : current.resolvedAt,
        history: [
          ...current.history.map((entry) => ({ ...entry })),
          {
            status: input.status,
            changedByUserId: input.changedByUserId,
            changedAt: input.changedAt,
            note: input.note,
          },
        ],
      };
      list[index] = updated;
      return cloneIssue(updated);
    },
  };
}
