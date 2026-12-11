import 'package:flutter/foundation.dart';

import '../../../core/api/api_client.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/task_report_draft.dart';
import 'task_report_drafts_repository.dart';

@immutable
class TaskReportSyncBatchResult {
  const TaskReportSyncBatchResult({
    this.syncedCount = 0,
    this.retryLaterCount = 0,
    this.failedCount = 0,
    this.abortedByScopeChange = false,
  });

  final int syncedCount;
  final int retryLaterCount;
  final int failedCount;
  final bool abortedByScopeChange;
}

/// Synchronise les comptes rendus photo mis en file via le protocole API réel
/// (soumission idempotente -> URL présignée PUT -> transfert binaire -> confirmation),
/// avec reprise après interruption sans double envoi et cloisonnement strict compte/ferme.
class TaskReportSyncService {
  TaskReportSyncService({
    required ApiClient api,
    required TaskReportDraftsRepository drafts,
    required DateTime Function() clock,
    @visibleForTesting Future<void> Function(TaskReportDraft draft, PendingTaskPhoto photo, int index)? beforePhotoStep,
  }) : _api = api,
       _drafts = drafts,
       _clock = clock,
       _beforePhotoStep = beforePhotoStep;

  final ApiClient _api;
  final TaskReportDraftsRepository _drafts;
  final DateTime Function() _clock;
  final Future<void> Function(TaskReportDraft draft, PendingTaskPhoto photo, int index)? _beforePhotoStep;

  /// Envoie ou reprend tous les brouillons `queued`/`syncing` du périmètre strict
  /// `(organizationId, userId, farmIds)`.
  Future<TaskReportSyncBatchResult> syncScope({
    required String organizationId,
    required String userId,
    required Set<String> farmIds,
    bool Function()? isScopeStillActive,
  }) async {
    if (farmIds.isEmpty) return const TaskReportSyncBatchResult();
    bool stillActive() => isScopeStillActive?.call() ?? true;

    final pendingDrafts = await _drafts.listSyncableForScope(
      organizationId: organizationId,
      userId: userId,
      farmIds: farmIds,
    );

    var syncedCount = 0;
    var retryLaterCount = 0;
    var failedCount = 0;

    for (final draft in pendingDrafts) {
      if (!stillActive()) {
        return TaskReportSyncBatchResult(
          syncedCount: syncedCount,
          retryLaterCount: retryLaterCount,
          failedCount: failedCount,
          abortedByScopeChange: true,
        );
      }
      final outcome = await _syncSingleDraft(draft, stillActive: stillActive);
      switch (outcome) {
        case _SingleOutcome.synced:
          syncedCount += 1;
        case _SingleOutcome.retryLater:
          retryLaterCount += 1;
        case _SingleOutcome.failed:
          failedCount += 1;
        case _SingleOutcome.superseded:
          // La génération a été remplacée par une correction plus récente : ne pas compter
          // d'erreur ni toucher au nouveau brouillon.
          break;
        case _SingleOutcome.scopeChanged:
          return TaskReportSyncBatchResult(
            syncedCount: syncedCount,
            retryLaterCount: retryLaterCount,
            failedCount: failedCount,
            abortedByScopeChange: true,
          );
      }
    }

    return TaskReportSyncBatchResult(
      syncedCount: syncedCount,
      retryLaterCount: retryLaterCount,
      failedCount: failedCount,
    );
  }

  Future<_SingleOutcome> _syncSingleDraft(TaskReportDraft initialDraft, {required bool Function() stillActive}) async {
    final revSuffix = initialDraft.previousRevision == null ? '' : '-rev-${initialDraft.previousRevision! + 1}';
    final idempotencyKey = initialDraft.idempotencyKey ?? 'report-${initialDraft.id}$revSuffix';
    final basePath =
        '/v1/organizations/${initialDraft.organizationId}/farms/${initialDraft.farmId}/tasks/${initialDraft.taskId}/reports';

    try {
      if (!stillActive()) return _SingleOutcome.scopeChanged;
      final enteredSyncing = await _drafts.markSyncing(
        draft: initialDraft,
        idempotencyKey: idempotencyKey,
        now: _clock(),
      );
      if (!enteredSyncing) return _SingleOutcome.superseded;

      // Étape 1 : soumission idempotente du compte rendu (ignorée si déjà confirmée sur serveur).
      if (initialDraft.serverReportId == null) {
        if (!stillActive()) return _SingleOutcome.scopeChanged;
        final submitted = await _api.postJson(
          basePath,
          headers: {'Idempotency-Key': idempotencyKey},
          body: {
            'comment': initialDraft.comment,
            'quantityNote': initialDraft.quantityNote,
            if (initialDraft.previousRevision != null) 'previousRevision': initialDraft.previousRevision,
            'photos': [
              for (final photo in initialDraft.photos)
                {'id': photo.id, 'fileName': photo.fileName, 'mimeType': photo.mimeType, 'sizeBytes': photo.sizeBytes},
            ],
          },
        );
        if (!stillActive()) return _SingleOutcome.scopeChanged;
        final reportId = submitted['id'];
        if (reportId is! String || reportId.isEmpty) {
          throw const ServerFailure();
        }
        final recorded = await _drafts.markServerReportSubmitted(
          draft: initialDraft,
          expectedIdempotencyKey: idempotencyKey,
          serverReportId: reportId,
          now: _clock(),
        );
        if (!recorded) return _SingleOutcome.superseded;
      }

      // Étape 2 : transfert binaire et confirmation de chaque photo non encore confirmée.
      for (var i = 0; i < initialDraft.photos.length; i += 1) {
        final photo = initialDraft.photos[i];
        if (photo.status == PendingPhotoStatus.confirmed) continue;
        if (!stillActive()) return _SingleOutcome.scopeChanged;

        if (_beforePhotoStep != null) {
          await _beforePhotoStep(initialDraft, photo, i);
          if (!stillActive()) return _SingleOutcome.scopeChanged;
        }

        // Vérifie avant chaque appel réseau que cette génération n'a pas été remplacée.
        final stillCurrentBeforePhoto = await _drafts.getByGeneration(
          draft: initialDraft,
          expectedIdempotencyKey: idempotencyKey,
        );
        if (stillCurrentBeforePhoto == null) return _SingleOutcome.superseded;

        final attachmentBase = '$basePath/attachments/${photo.id}';
        final uploadGrant = await _api.postJson('$attachmentBase/upload-url');
        if (!stillActive()) return _SingleOutcome.scopeChanged;
        final serverPhoto = uploadGrant['photo'];
        final serverStatus = serverPhoto is Map ? serverPhoto['status'] : null;
        final upload = uploadGrant['upload'];

        // Ne jamais confirmer une photo sur simple absence de `upload` : seul un statut
        // explicite `ready` prouve que le serveur a vérifié l'objet stocké.
        if (serverStatus == 'ready') {
          final updated = await _drafts.markPhotoStatus(
            draft: initialDraft,
            photoId: photo.id,
            status: PendingPhotoStatus.confirmed,
          );
          if (!updated) return _SingleOutcome.superseded;
          continue;
        }

        if (upload is! Map) {
          throw const ServerFailure();
        }
        final rawUrl = upload['url'];
        final rawHeaders = upload['headers'];
        if (rawUrl is! String || rawUrl.isEmpty || rawHeaders is! Map) {
          throw const ServerFailure();
        }
        final uploadUri = Uri.tryParse(rawUrl);
        if (uploadUri == null) {
          throw const ServerFailure();
        }
        final signedHeaders = {
          for (final entry in rawHeaders.entries)
            if (entry.value is String) '${entry.key}': entry.value as String,
        };

        if (!stillActive()) return _SingleOutcome.scopeChanged;
        await _api.putBinary(uploadUri, bytes: photo.bytes, headers: signedHeaders);
        if (!stillActive()) return _SingleOutcome.scopeChanged;
        final markedUploaded = await _drafts.markPhotoStatus(
          draft: initialDraft,
          photoId: photo.id,
          status: PendingPhotoStatus.uploaded,
        );
        if (!markedUploaded) return _SingleOutcome.superseded;

        if (!stillActive()) return _SingleOutcome.scopeChanged;
        final confirmed = await _api.postJson('$attachmentBase/confirm');
        if (!stillActive()) return _SingleOutcome.scopeChanged;
        if (confirmed['status'] != 'ready') {
          throw const ServerFailure();
        }
        final markedConfirmed = await _drafts.markPhotoStatus(
          draft: initialDraft,
          photoId: photo.id,
          status: PendingPhotoStatus.confirmed,
        );
        if (!markedConfirmed) return _SingleOutcome.superseded;
      }

      // Étape 3 : relire STRICTEMENT cette même génération (jamais la nouvelle par portée)
      // et marquer `synced` via CAS atomique uniquement si toutes ses photos sont confirmées.
      if (!stillActive()) return _SingleOutcome.scopeChanged;
      final reloaded = await _drafts.getByGeneration(draft: initialDraft, expectedIdempotencyKey: idempotencyKey);
      if (!stillActive()) return _SingleOutcome.scopeChanged;
      if (reloaded == null) return _SingleOutcome.superseded;
      if (!reloaded.allPhotosConfirmed) {
        throw const ServerFailure();
      }
      final markedSynced = await _drafts.markSynced(
        draft: reloaded,
        expectedIdempotencyKey: idempotencyKey,
        now: _clock(),
      );
      return markedSynced ? _SingleOutcome.synced : _SingleOutcome.superseded;
    } on AppFailure catch (failure) {
      if (!stillActive()) return _SingleOutcome.scopeChanged;
      if (failure.retryable) {
        final updated = await _drafts.markRetryLater(
          draft: initialDraft,
          expectedIdempotencyKey: idempotencyKey,
          errorMessage: failure.message,
          now: _clock(),
        );
        return updated ? _SingleOutcome.retryLater : _SingleOutcome.superseded;
      }
      final updated = await _drafts.markSyncFailed(
        draft: initialDraft,
        expectedIdempotencyKey: idempotencyKey,
        errorMessage: failure.message,
        now: _clock(),
      );
      return updated ? _SingleOutcome.failed : _SingleOutcome.superseded;
    }
  }
}

enum _SingleOutcome { synced, retryLater, failed, superseded, scopeChanged }
