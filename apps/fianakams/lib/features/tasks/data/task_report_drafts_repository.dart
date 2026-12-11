import 'dart:math';

import 'package:drift/drift.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/storage/local_database.dart';
import '../domain/task_item.dart';
import '../domain/task_report_draft.dart';

/// Persistance locale des brouillons de compte rendu et des photos en attente,
/// strictement cloisonnée dans le périmètre `(organizationId, userId, farmId, taskId)`.
class TaskReportDraftsRepository {
  TaskReportDraftsRepository(this._database, {String Function()? idGenerator})
    : _generateId = idGenerator ?? _generateLocalUuid;

  final LocalDatabase _database;
  final String Function() _generateId;

  /// Tous les brouillons du compte actif dans l'entreprise et les fermes visibles, indexés par `taskId`.
  Future<Map<String, TaskReportDraft>> listForScope({
    required String organizationId,
    required String userId,
    required Set<String> farmIds,
  }) async {
    final draftRows = await _database.listTaskReportDraftRows(
      organizationId: organizationId,
      userId: userId,
      farmIds: farmIds,
    );
    if (draftRows.isEmpty) return const {};
    final photoRows = await _database.listPendingPhotoRows(
      organizationId: organizationId,
      userId: userId,
      draftIds: draftRows.map((d) => d.id),
    );
    final photosByDraft = <String, List<PendingTaskPhoto>>{};
    for (final row in photoRows) {
      photosByDraft.putIfAbsent(row.draftId, () => []).add(_photoFromRow(row));
    }
    return {for (final row in draftRows) row.taskId: _draftFromRow(row, photosByDraft[row.id] ?? const [])};
  }

  /// Brouillon local d'une tâche pour le compte actif, ou `null` si absent ou hors périmètre.
  Future<TaskReportDraft?> getForTask({required TaskItem task, required String userId}) async {
    if (task.assigneeUserId != userId) return null;
    final row = await _database.findTaskReportDraftRow(
      organizationId: task.organizationId,
      userId: userId,
      farmId: task.farmId,
      taskId: task.id,
    );
    if (row == null) return null;
    final photoRows = await _database.listPendingPhotoRows(
      organizationId: task.organizationId,
      userId: userId,
      draftIds: [row.id],
    );
    return _draftFromRow(row, photoRows.map(_photoFromRow).toList(growable: false));
  }

  /// Enregistre ou met à jour de façon atomique le brouillon local et ses photos en attente.
  ///
  /// Refuse toute écriture si la tâche n'est pas assignée au compte actif ou n'est plus ouverte
  /// à la saisie ([PermissionFailure]), ou si les champs / photos sont invalides ([ValidationFailure]).
  Future<TaskReportDraft> saveDraft({
    required TaskItem task,
    required String userId,
    required String comment,
    String? quantityNote,
    required List<PendingTaskPhoto> photos,
    required DateTime now,
    int? previousRevision,
  }) async {
    if (!canEditTaskReportDraft(task: task, currentUserId: userId)) {
      throw const PermissionFailure();
    }
    final fieldErrors = validateTaskReportDraftInput(comment: comment, quantityNote: quantityNote, photos: photos);
    if (fieldErrors.isNotEmpty) {
      throw ValidationFailure(fieldErrors: fieldErrors);
    }

    final utcNow = now.toUtc();
    final normalizedQuantity = quantityNote?.trim();
    final companions = [
      for (final photo in photos)
        PendingTaskReportPhotosCompanion.insert(
          id: photo.id.isEmpty ? _generateId() : photo.id,
          draftId: '',
          organizationId: task.organizationId,
          farmId: task.farmId,
          taskId: task.id,
          userId: userId,
          fileName: photo.fileName.trim(),
          mimeType: photo.mimeType,
          sizeBytes: photo.bytes.length,
          bytes: photo.bytes,
          uploadStatus: Value(PendingPhotoStatus.pendingUpload.storageValue),
          createdAt: photo.createdAt.toUtc(),
        ),
    ];

    final TaskReportDraftRow savedRow;
    try {
      savedRow = await _database.upsertTaskReportDraftWithPhotos(
        draftId: _generateId(),
        organizationId: task.organizationId,
        farmId: task.farmId,
        taskId: task.id,
        userId: userId,
        comment: comment,
        quantityNote: normalizedQuantity == null || normalizedQuantity.isEmpty ? null : normalizedQuantity,
        now: utcNow,
        photos: companions,
        previousRevision: previousRevision,
      );
    } on DraftFrozenException {
      throw const ConflictFailure();
    }
    final savedPhotos = await _database.listPendingPhotoRows(
      organizationId: task.organizationId,
      userId: userId,
      draftIds: [savedRow.id],
    );
    return _draftFromRow(savedRow, savedPhotos.map(_photoFromRow).toList(growable: false));
  }

  /// Supprime le brouillon local et ses photos en attente dans le périmètre du compte et de la tâche.
  /// Refuse si le brouillon a déjà été figé pour l'envoi ([ConflictFailure]).
  Future<void> deleteDraft({required TaskItem task, required String userId}) async {
    if (!canEditTaskReportDraft(task: task, currentUserId: userId)) {
      throw const PermissionFailure();
    }
    try {
      await _database.deleteTaskReportDraft(
        organizationId: task.organizationId,
        userId: userId,
        farmId: task.farmId,
        taskId: task.id,
      );
    } on DraftFrozenException {
      throw const ConflictFailure();
    }
  }

  /// Met un brouillon local en attente d'envoi en figeant atomiquement son corps et sa clé
  /// d'idempotence dans SQLite. Une mise en file répétée réutilise la même clé sans doublon.
  Future<TaskReportDraft> queueDraftForSync({
    required TaskItem task,
    required String userId,
    required DateTime now,
  }) async {
    if (!canEditTaskReportDraft(task: task, currentUserId: userId)) {
      throw const PermissionFailure();
    }
    final queuedRow = await _database.queueTaskReportDraftAtomically(
      organizationId: task.organizationId,
      userId: userId,
      farmId: task.farmId,
      taskId: task.id,
      updatedAt: now.toUtc(),
    );
    if (queuedRow == null) {
      throw const NotFoundFailure();
    }
    final photoRows = await _database.listPendingPhotoRows(
      organizationId: task.organizationId,
      userId: userId,
      draftIds: [queuedRow.id],
    );
    return _draftFromRow(queuedRow, photoRows.map(_photoFromRow).toList(growable: false));
  }

  /// Lit un brouillon précis dans son périmètre strict (sans exiger l'objet [TaskItem] complet).
  Future<TaskReportDraft?> getByScope({
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
  }) async {
    final row = await _database.findTaskReportDraftRow(
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    );
    if (row == null) return null;
    final photoRows = await _database.listPendingPhotoRows(
      organizationId: organizationId,
      userId: userId,
      draftIds: [row.id],
    );
    return _draftFromRow(row, photoRows.map(_photoFromRow).toList(growable: false));
  }

  /// Lit une génération précise de brouillon (liée à `draftId`, `previousRevision` et `idempotencyKey`)
  /// pour empêcher tout envoi obsolète de relire ou marquer une nouvelle génération.
  Future<TaskReportDraft?> getByGeneration({
    required TaskReportDraft draft,
    required String expectedIdempotencyKey,
  }) async {
    final row = await _database.findTaskReportDraftByGeneration(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: expectedIdempotencyKey,
    );
    if (row == null) return null;
    final photoRows = await _database.listPendingPhotoRows(
      organizationId: draft.organizationId,
      userId: draft.userId,
      draftIds: [row.id],
    );
    return _draftFromRow(row, photoRows.map(_photoFromRow).toList(growable: false));
  }

  /// Indique si ce compte a au moins un brouillon `queued`/`syncing` enregistré localement.
  /// Ne retourne aucune donnée et ne permet jamais un envoi hors périmètre.
  Future<bool> hasAnySyncableForUser(String userId) => _database.hasAnySyncableTaskReportDraftForUser(userId);

  /// Liste les brouillons prêts à être envoyés ou repris (`queued` ou `syncing` interrompu)
  /// dans le périmètre strict `(organizationId, userId, farmIds)`.
  Future<List<TaskReportDraft>> listSyncableForScope({
    required String organizationId,
    required String userId,
    required Set<String> farmIds,
  }) async {
    final all = await listForScope(organizationId: organizationId, userId: userId, farmIds: farmIds);
    return all.values.where((draft) => draft.needsSync).toList(growable: false);
  }

  Future<bool> markSyncing({
    required TaskReportDraft draft,
    required String idempotencyKey,
    required DateTime now,
  }) async {
    final updated = await _database.updateTaskReportDraftSyncState(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: draft.idempotencyKey,
      allowedSyncStatuses: const ['queued', 'syncing'],
      syncStatus: TaskReportLocalStatus.syncing.storageValue,
      idempotencyKey: Value(idempotencyKey),
      lastSyncError: const Value(null),
      updatedAt: now.toUtc(),
    );
    return updated > 0;
  }

  Future<bool> markServerReportSubmitted({
    required TaskReportDraft draft,
    required String expectedIdempotencyKey,
    required String serverReportId,
    required DateTime now,
  }) async {
    final updated = await _database.updateTaskReportDraftSyncState(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: expectedIdempotencyKey,
      allowedSyncStatuses: const ['queued', 'syncing'],
      syncStatus: TaskReportLocalStatus.syncing.storageValue,
      serverReportId: Value(serverReportId),
      lastSyncError: const Value(null),
      updatedAt: now.toUtc(),
    );
    return updated > 0;
  }

  Future<bool> markPhotoStatus({
    required TaskReportDraft draft,
    required String photoId,
    required PendingPhotoStatus status,
  }) async {
    final updated = await _database.updatePendingPhotoUploadStatus(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      photoId: photoId,
      uploadStatus: status.storageValue,
    );
    return updated > 0;
  }

  Future<bool> markSynced({
    required TaskReportDraft draft,
    required String expectedIdempotencyKey,
    required DateTime now,
  }) async {
    final updated = await _database.updateTaskReportDraftSyncState(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: expectedIdempotencyKey,
      allowedSyncStatuses: const ['queued', 'syncing'],
      syncStatus: TaskReportLocalStatus.synced.storageValue,
      lastSyncError: const Value(null),
      updatedAt: now.toUtc(),
    );
    return updated > 0;
  }

  Future<bool> markRetryLater({
    required TaskReportDraft draft,
    required String expectedIdempotencyKey,
    required String errorMessage,
    required DateTime now,
  }) async {
    final updated = await _database.updateTaskReportDraftSyncState(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: expectedIdempotencyKey,
      allowedSyncStatuses: const ['queued', 'syncing'],
      syncStatus: TaskReportLocalStatus.queued.storageValue,
      lastSyncError: Value(errorMessage),
      updatedAt: now.toUtc(),
    );
    return updated > 0;
  }

  Future<bool> markSyncFailed({
    required TaskReportDraft draft,
    required String expectedIdempotencyKey,
    required String errorMessage,
    required DateTime now,
  }) async {
    final updated = await _database.updateTaskReportDraftSyncState(
      draftId: draft.id,
      organizationId: draft.organizationId,
      userId: draft.userId,
      farmId: draft.farmId,
      taskId: draft.taskId,
      expectedPreviousRevision: draft.previousRevision,
      expectedIdempotencyKey: expectedIdempotencyKey,
      allowedSyncStatuses: const ['queued', 'syncing'],
      syncStatus: TaskReportLocalStatus.syncFailed.storageValue,
      lastSyncError: Value(errorMessage),
      updatedAt: now.toUtc(),
    );
    return updated > 0;
  }

  /// Fabrique un objet [PendingTaskPhoto] local avec identifiant unique avant sauvegarde.
  PendingTaskPhoto createPendingPhoto({
    required String fileName,
    required String mimeType,
    required Uint8List bytes,
    required DateTime now,
  }) => PendingTaskPhoto(
    id: _generateId(),
    fileName: fileName.trim(),
    mimeType: mimeType,
    sizeBytes: bytes.length,
    bytes: bytes,
    status: PendingPhotoStatus.pendingUpload,
    createdAt: now.toUtc(),
  );

  static TaskReportDraft _draftFromRow(TaskReportDraftRow row, List<PendingTaskPhoto> photos) => TaskReportDraft(
    id: row.id,
    organizationId: row.organizationId,
    farmId: row.farmId,
    taskId: row.taskId,
    userId: row.userId,
    comment: row.comment,
    quantityNote: row.quantityNote,
    status: TaskReportLocalStatus.fromStorage(row.syncStatus),
    photos: List.unmodifiable(photos),
    createdAt: row.createdAt.toUtc(),
    updatedAt: row.updatedAt.toUtc(),
    idempotencyKey: row.idempotencyKey,
    serverReportId: row.serverReportId,
    lastSyncError: row.lastSyncError,
    previousRevision: row.previousRevision,
  );

  static PendingTaskPhoto _photoFromRow(PendingTaskReportPhotoRow row) => PendingTaskPhoto(
    id: row.id,
    fileName: row.fileName,
    mimeType: row.mimeType,
    sizeBytes: row.sizeBytes,
    bytes: row.bytes,
    status: PendingPhotoStatus.fromStorage(row.uploadStatus),
    createdAt: row.createdAt.toUtc(),
  );
}

final _random = Random.secure();

String _generateLocalUuid() {
  final bytes = List<int>.generate(16, (_) => _random.nextInt(256));
  bytes[6] = (bytes[6] & 0x0f) | 0x40;
  bytes[8] = (bytes[8] & 0x3f) | 0x80;
  String hex(int b) => b.toRadixString(16).padLeft(2, '0');
  final raw = bytes.map(hex).join();
  return '${raw.substring(0, 8)}-${raw.substring(8, 12)}-${raw.substring(12, 16)}-'
      '${raw.substring(16, 20)}-${raw.substring(20)}';
}
