import 'dart:math' as math;
import 'dart:typed_data';

import '../../../core/api/api_client.dart';
import '../../../core/api/binary_put_transport.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/task_report_draft.dart';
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

  /// Récupère en mémoire vive uniquement les octets d'une photo confirmée (`ready`) de la
  /// révision courante, via l'URL présignée privée locale (sans lien public, sans redirection,
  /// sans transfert de jeton hors de l'API locale et sans stockage client persistant).
  ///
  /// - Vérifie [isContextValid] et [cancelToken] avant `download-url`, **entre** la demande
  ///   de référence et le transfert binaire, et après réception.
  /// - Borne le flux binaire avant accumulation selon `min(photo.sizeBytes, taskReportMaxPhotoBytes)`.
  Future<Uint8List> fetchPhotoBytes({
    required String organizationId,
    required String farmId,
    required String taskId,
    required String photoId,
    required int expectedRevision,
    BinaryRequestCancelToken? cancelToken,
    bool Function()? isContextValid,
  }) async {
    void ensureStillValid() {
      if ((cancelToken?.isCancelled ?? false) || (isContextValid != null && !isContextValid())) {
        cancelToken?.cancel();
        throw const NetworkFailure();
      }
    }

    ensureStillValid();
    final json = await _api.getJson(
      '/v1/organizations/$organizationId/farms/$farmId/tasks/$taskId/reports/attachments/$photoId/download-url',
      query: {'revision': '$expectedRevision'},
      cancelToken: cancelToken,
    );
    ensureStillValid();

    final rawPhoto = json['photo'];
    final rawDownload = json['download'];
    if (rawPhoto is! Map<String, dynamic> || rawDownload is! Map<String, dynamic>) {
      throw const ServerFailure();
    }
    final photo = ServerTaskReportPhoto.fromJson(rawPhoto);
    if (photo.id != photoId || photo.status != ServerTaskReportPhotoStatus.ready) {
      throw const ConflictFailure();
    }
    if (photo.sizeBytes <= 0 || photo.sizeBytes > taskReportMaxPhotoBytes) {
      throw const ServerFailure();
    }
    final method = rawDownload['method'];
    final rawUrl = rawDownload['url'];
    if (method != 'GET' || rawUrl is! String || rawUrl.isEmpty) {
      throw const ServerFailure();
    }
    final downloadUri = Uri.tryParse(rawUrl);
    if (downloadUri == null) {
      throw const ServerFailure();
    }

    ensureStillValid();
    final streamLimit = math.min(photo.sizeBytes, taskReportMaxPhotoBytes);
    final bytes = await _api.getBinary(downloadUri, maxBytes: streamLimit, cancelToken: cancelToken);
    ensureStillValid();

    if (bytes.length != photo.sizeBytes) {
      throw const ServerFailure();
    }
    final signatureError = validatePendingPhoto(fileName: photo.fileName, mimeType: photo.mimeType, bytes: bytes);
    if (signatureError != null) {
      throw const ServerFailure();
    }
    return bytes;
  }
}
