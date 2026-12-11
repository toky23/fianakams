import '../../../core/api/api_client.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/task_issue.dart';

/// Client API locale pour signaler un souci sur une tâche et suivre son traitement.
class TaskIssuesRepository {
  TaskIssuesRepository(this._api);

  final ApiClient _api;

  Future<List<TaskIssue>> listForTask({
    required String organizationId,
    required String farmId,
    required String taskId,
  }) async {
    final json = await _api.getJson('/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/issues');
    final items = json['items'];
    if (items is! List) throw const ServerFailure();
    return items.whereType<Map<String, dynamic>>().map(TaskIssue.fromJson).toList();
  }

  Future<TaskIssue> createIssue({
    required String organizationId,
    required String farmId,
    required String taskId,
    required String idempotencyKey,
    required String description,
    required TaskIssueSeverity severity,
    required bool isBlocking,
  }) async {
    final json = await _api.postJson(
      '/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/issues',
      headers: {'Idempotency-Key': idempotencyKey},
      body: {'description': description.trim(), 'severity': severity.apiValue, 'isBlocking': isBlocking},
    );
    return TaskIssue.fromJson(json);
  }

  Future<TaskIssue> updateStatus({
    required String organizationId,
    required String farmId,
    required String taskId,
    required String issueId,
    required TaskIssueStatus status,
    String? note,
  }) async {
    if (status != TaskIssueStatus.inProgress && status != TaskIssueStatus.resolved) {
      throw const ValidationFailure(
        fieldErrors: {
          'status': ['État cible invalide.'],
        },
      );
    }
    final normalized = note?.trim();
    final json = await _api.postJson(
      '/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/issues/$issueId/status',
      body: {'status': status.apiValue, 'note': normalized == null || normalized.isEmpty ? null : normalized},
    );
    return TaskIssue.fromJson(json);
  }
}
