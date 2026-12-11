import '../../../core/api/api_client.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/task_report_review.dart';

/// Client API locale pour consulter un compte rendu soumis et enregistrer la décision
/// du responsable autorisé (validation ou demande de correction motivée).
class TaskReportReviewRepository {
  TaskReportReviewRepository(this._api);

  final ApiClient _api;

  Future<ServerTaskReport?> getForTask({
    required String organizationId,
    required String farmId,
    required String taskId,
  }) async {
    final json = await _api.getJson('/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/reports');
    final items = json['items'];
    if (items is! List) throw const ServerFailure();
    if (items.isEmpty) return null;
    final first = items.first;
    if (first is! Map<String, dynamic>) throw const ServerFailure();
    return ServerTaskReport.fromJson(first);
  }

  Future<ServerTaskReport> reviewReport({
    required String organizationId,
    required String farmId,
    required String taskId,
    required TaskReportValidationStatus decision,
    String? reviewNote,
    int? expectedRevision,
  }) async {
    if (decision != TaskReportValidationStatus.validated && decision != TaskReportValidationStatus.rejected) {
      throw const ValidationFailure(
        fieldErrors: {
          'decision': ['Décision invalide.'],
        },
      );
    }
    final normalized = reviewNote?.trim();
    final json = await _api.postJson(
      '/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/reports/review',
      body: {
        'decision': decision.apiValue,
        'reviewNote': normalized == null || normalized.isEmpty ? null : normalized,
        'revision': ?expectedRevision,
      },
    );
    return ServerTaskReport.fromJson(json);
  }
}
