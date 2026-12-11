import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'local_database.g.dart';

/// Levée lorsque l'on tente de modifier ou supprimer un brouillon déjà figé pour l'envoi.
class DraftFrozenException implements Exception {
  const DraftFrozenException();
}

/// Table de diagnostic de l'étape 0 : prouve l'écriture et la relecture locales.
/// Le cache métier et l'outbox (étape 4) la remplaceront.
class StorageProbes extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get label => text()();
  DateTimeColumn get createdAt => dateTime()();
}

/// Brouillon local de compte rendu d'une tâche, conservé hors connexion dans le périmètre
/// strict `(organizationId, userId, farmId, taskId)`. Un seul brouillon par tâche et par compte.
@DataClassName('TaskReportDraftRow')
class TaskReportDrafts extends Table {
  TextColumn get id => text()();
  TextColumn get organizationId => text()();
  TextColumn get farmId => text()();
  TextColumn get taskId => text()();
  TextColumn get userId => text()();
  TextColumn get comment => text()();
  TextColumn get quantityNote => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('local_draft'))();
  TextColumn get idempotencyKey => text().nullable()();
  TextColumn get serverReportId => text().nullable()();
  TextColumn get lastSyncError => text().nullable()();
  IntColumn get previousRevision => integer().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  DateTimeColumn get updatedAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {organizationId, userId, taskId},
  ];
}

/// Photo fictive ou locale en attente d'envoi, liée à un brouillon de compte rendu
/// dans le même périmètre `(organizationId, userId, farmId, taskId)`.
@DataClassName('PendingTaskReportPhotoRow')
class PendingTaskReportPhotos extends Table {
  TextColumn get id => text()();
  TextColumn get draftId => text().references(TaskReportDrafts, #id, onDelete: KeyAction.cascade)();
  TextColumn get organizationId => text()();
  TextColumn get farmId => text()();
  TextColumn get taskId => text()();
  TextColumn get userId => text()();
  TextColumn get fileName => text()();
  TextColumn get mimeType => text()();
  IntColumn get sizeBytes => integer()();
  BlobColumn get bytes => blob()();
  TextColumn get uploadStatus => text().withDefault(const Constant('pending_upload'))();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

@DriftDatabase(tables: [StorageProbes, TaskReportDrafts, PendingTaskReportPhotos])
class LocalDatabase extends _$LocalDatabase {
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 4;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from < 2) {
        await m.createTable(taskReportDrafts);
        await m.createTable(pendingTaskReportPhotos);
      } else {
        if (from < 3) {
          await m.addColumn(taskReportDrafts, taskReportDrafts.idempotencyKey);
          await m.addColumn(taskReportDrafts, taskReportDrafts.serverReportId);
          await m.addColumn(taskReportDrafts, taskReportDrafts.lastSyncError);
        }
        if (from < 4) {
          await m.addColumn(taskReportDrafts, taskReportDrafts.previousRevision);
        }
      }
    },
    beforeOpen: (details) async {
      await customStatement('PRAGMA foreign_keys = ON');
    },
  );

  Future<int> writeProbe(String label, DateTime now) =>
      into(storageProbes).insert(StorageProbesCompanion.insert(label: label, createdAt: now));

  Future<int> countProbes() async {
    final count = storageProbes.id.count();
    final row = await (selectOnly(storageProbes)..addColumns([count])).getSingle();
    return row.read(count) ?? 0;
  }

  /// Lit les brouillons du compte dans l'entreprise et les fermes demandées.
  Future<List<TaskReportDraftRow>> listTaskReportDraftRows({
    required String organizationId,
    required String userId,
    required Set<String> farmIds,
  }) async {
    if (farmIds.isEmpty) return const [];
    return (select(taskReportDrafts)
          ..where((t) => t.organizationId.equals(organizationId) & t.userId.equals(userId) & t.farmId.isIn(farmIds))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt), (t) => OrderingTerm.asc(t.id)]))
        .get();
  }

  /// Lit un brouillon unique pour le compte et la tâche donnés.
  Future<TaskReportDraftRow?> findTaskReportDraftRow({
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
  }) =>
      (select(taskReportDrafts)..where(
            (t) =>
                t.organizationId.equals(organizationId) &
                t.userId.equals(userId) &
                t.farmId.equals(farmId) &
                t.taskId.equals(taskId),
          ))
          .getSingleOrNull();

  /// Lit les photos en attente pour un ensemble de brouillons dans le périmètre du compte.
  Future<List<PendingTaskReportPhotoRow>> listPendingPhotoRows({
    required String organizationId,
    required String userId,
    required Iterable<String> draftIds,
  }) async {
    final ids = draftIds.toSet();
    if (ids.isEmpty) return const [];
    return (select(pendingTaskReportPhotos)
          ..where((p) => p.organizationId.equals(organizationId) & p.userId.equals(userId) & p.draftId.isIn(ids))
          ..orderBy([(p) => OrderingTerm.asc(p.createdAt), (p) => OrderingTerm.asc(p.id)]))
        .get();
  }

  /// Enregistre ou met à jour de façon atomique le brouillon et ses photos en attente.
  /// Un brouillon existant pour `(organizationId, userId, taskId)` est mis à jour sur place
  /// sans créer de doublon.
  Future<TaskReportDraftRow> upsertTaskReportDraftWithPhotos({
    required String draftId,
    required String organizationId,
    required String farmId,
    required String taskId,
    required String userId,
    required String comment,
    required String? quantityNote,
    required DateTime now,
    required List<PendingTaskReportPhotosCompanion> photos,
    int? previousRevision,
  }) => transaction(() async {
    final existing = await findTaskReportDraftRow(
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    );
    final isReplacingOldRevisionDraftForCorrection =
        previousRevision != null &&
        existing != null &&
        (existing.previousRevision == null || existing.previousRevision! < previousRevision);
    if (existing != null &&
        !isReplacingOldRevisionDraftForCorrection &&
        (existing.syncStatus != 'local_draft' || existing.idempotencyKey != null || existing.serverReportId != null)) {
      throw const DraftFrozenException();
    }
    // Remplacement pour correction d'une ancienne révision : générer une toute nouvelle ligne
    // avec un `draftId` frais afin d'invalider atomiquement tous les callbacks en vol de l'ancienne génération.
    if (isReplacingOldRevisionDraftForCorrection) {
      await (delete(pendingTaskReportPhotos)..where(
            (p) =>
                p.draftId.equals(existing.id) &
                p.organizationId.equals(organizationId) &
                p.userId.equals(userId) &
                p.farmId.equals(farmId) &
                p.taskId.equals(taskId),
          ))
          .go();
      await (delete(taskReportDrafts)..where(
            (t) =>
                t.id.equals(existing.id) &
                t.organizationId.equals(organizationId) &
                t.userId.equals(userId) &
                t.farmId.equals(farmId) &
                t.taskId.equals(taskId),
          ))
          .go();
    }
    final isInsert = existing == null || isReplacingOldRevisionDraftForCorrection;
    final effectiveDraftId = isInsert ? draftId : existing.id;
    final createdAt = isInsert ? now : existing.createdAt;
    if (isInsert) {
      await into(taskReportDrafts).insert(
        TaskReportDraftsCompanion.insert(
          id: effectiveDraftId,
          organizationId: organizationId,
          farmId: farmId,
          taskId: taskId,
          userId: userId,
          comment: comment,
          quantityNote: Value(quantityNote),
          previousRevision: Value(previousRevision),
          createdAt: createdAt,
          updatedAt: now,
        ),
      );
    } else {
      await (update(taskReportDrafts)..where(
            (t) =>
                t.id.equals(effectiveDraftId) &
                t.organizationId.equals(organizationId) &
                t.userId.equals(userId) &
                t.farmId.equals(farmId) &
                t.taskId.equals(taskId),
          ))
          .write(
            TaskReportDraftsCompanion(
              comment: Value(comment),
              quantityNote: Value(quantityNote),
              syncStatus: const Value('local_draft'),
              idempotencyKey: const Value(null),
              serverReportId: const Value(null),
              lastSyncError: const Value(null),
              previousRevision: Value(previousRevision),
              updatedAt: Value(now),
            ),
          );
    }
    await (delete(pendingTaskReportPhotos)..where(
          (p) =>
              p.draftId.equals(effectiveDraftId) &
              p.organizationId.equals(organizationId) &
              p.userId.equals(userId) &
              p.farmId.equals(farmId) &
              p.taskId.equals(taskId),
        ))
        .go();
    for (final photo in photos) {
      await into(pendingTaskReportPhotos).insert(
        photo.copyWith(
          draftId: Value(effectiveDraftId),
          organizationId: Value(organizationId),
          farmId: Value(farmId),
          taskId: Value(taskId),
          userId: Value(userId),
          uploadStatus: const Value('pending_upload'),
        ),
      );
    }
    return (await findTaskReportDraftRow(
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    ))!;
  });

  /// Lit une génération précise d'un brouillon (identifiée par `draftId`, `previousRevision`
  /// et `idempotencyKey`), afin qu'un envoi en vol ne relise jamais une génération ultérieure.
  Future<TaskReportDraftRow?> findTaskReportDraftByGeneration({
    required String draftId,
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
    required int? expectedPreviousRevision,
    required String expectedIdempotencyKey,
  }) =>
      (select(taskReportDrafts)..where(
            (t) =>
                t.id.equals(draftId) &
                t.organizationId.equals(organizationId) &
                t.userId.equals(userId) &
                t.farmId.equals(farmId) &
                t.taskId.equals(taskId) &
                (expectedPreviousRevision == null
                    ? t.previousRevision.isNull()
                    : t.previousRevision.equals(expectedPreviousRevision)) &
                t.idempotencyKey.equals(expectedIdempotencyKey),
          ))
          .getSingleOrNull();

  /// Met à jour l'état de synchronisation d'une génération précise de brouillon via CAS atomique
  /// SQLite (`draftId`, `previousRevision`, `idempotencyKey` éventuelle et statuts autorisés).
  /// Retourne `0` sans rien modifier si la génération a déjà été remplacée.
  Future<int> updateTaskReportDraftSyncState({
    required String draftId,
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
    required int? expectedPreviousRevision,
    String? expectedIdempotencyKey,
    Iterable<String>? allowedSyncStatuses,
    required String syncStatus,
    Value<String?> idempotencyKey = const Value.absent(),
    Value<String?> serverReportId = const Value.absent(),
    Value<String?> lastSyncError = const Value.absent(),
    required DateTime updatedAt,
  }) =>
      (update(taskReportDrafts)..where((t) {
            Expression<bool> cond =
                t.id.equals(draftId) &
                t.organizationId.equals(organizationId) &
                t.userId.equals(userId) &
                t.farmId.equals(farmId) &
                t.taskId.equals(taskId) &
                (expectedPreviousRevision == null
                    ? t.previousRevision.isNull()
                    : t.previousRevision.equals(expectedPreviousRevision));
            if (expectedIdempotencyKey != null) {
              cond = cond & t.idempotencyKey.equals(expectedIdempotencyKey);
            }
            if (allowedSyncStatuses != null) {
              cond = cond & t.syncStatus.isIn(allowedSyncStatuses);
            }
            return cond;
          }))
          .write(
            TaskReportDraftsCompanion(
              syncStatus: Value(syncStatus),
              idempotencyKey: idempotencyKey,
              serverReportId: serverReportId,
              lastSyncError: lastSyncError,
              updatedAt: Value(updatedAt),
            ),
          );

  /// Indique si ce compte possède au moins un brouillon en attente de synchronisation
  /// (`queued` ou `syncing`) sur cet appareil. Utilisé au démarrage à froid pour savoir
  /// s'il faut sonder `/v1/health` avant que le périmètre serveur (org/fermes) soit résolu.
  Future<bool> hasAnySyncableTaskReportDraftForUser(String userId) async {
    final rows =
        await (select(taskReportDrafts)
              ..where((t) => t.userId.equals(userId) & t.syncStatus.isIn(const ['queued', 'syncing']))
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }

  /// Met à jour l'état de transfert d'une photo rattachée à une génération précise (`draftId`)
  /// via CAS atomique SQLite. Retourne `0` si l'ancienne génération a été remplacée.
  Future<int> updatePendingPhotoUploadStatus({
    required String draftId,
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
    required String photoId,
    required String uploadStatus,
  }) =>
      (update(pendingTaskReportPhotos)..where(
            (p) =>
                p.id.equals(photoId) &
                p.draftId.equals(draftId) &
                p.organizationId.equals(organizationId) &
                p.userId.equals(userId) &
                p.farmId.equals(farmId) &
                p.taskId.equals(taskId),
          ))
          .write(PendingTaskReportPhotosCompanion(uploadStatus: Value(uploadStatus)));

  /// Met un brouillon en file et fige atomiquement sa clé d'idempotence dans une seule transaction.
  Future<TaskReportDraftRow?> queueTaskReportDraftAtomically({
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
    required DateTime updatedAt,
  }) => transaction(() async {
    final existing = await findTaskReportDraftRow(
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    );
    if (existing == null) return null;
    if (existing.syncStatus == 'synced') return existing;
    final revSuffix = existing.previousRevision == null ? '' : '-rev-${existing.previousRevision! + 1}';
    final stableKey = existing.idempotencyKey ?? 'report-${existing.id}$revSuffix';
    await updateTaskReportDraftSyncState(
      draftId: existing.id,
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
      expectedPreviousRevision: existing.previousRevision,
      syncStatus: 'queued',
      idempotencyKey: Value(stableKey),
      lastSyncError: const Value(null),
      updatedAt: updatedAt,
    );
    return findTaskReportDraftRow(organizationId: organizationId, userId: userId, farmId: farmId, taskId: taskId);
  });

  /// Supprime le brouillon et ses photos en attente dans le périmètre strict du compte et de la tâche.
  /// Refuse atomiquement toute suppression d'un brouillon déjà figé pour l'envoi.
  Future<int> deleteTaskReportDraft({
    required String organizationId,
    required String userId,
    required String farmId,
    required String taskId,
  }) => transaction(() async {
    final existing = await findTaskReportDraftRow(
      organizationId: organizationId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    );
    if (existing == null) return 0;
    if (existing.syncStatus != 'local_draft' || existing.idempotencyKey != null || existing.serverReportId != null) {
      throw const DraftFrozenException();
    }
    await (delete(pendingTaskReportPhotos)..where(
          (p) =>
              p.organizationId.equals(organizationId) &
              p.userId.equals(userId) &
              p.farmId.equals(farmId) &
              p.taskId.equals(taskId),
        ))
        .go();
    return (delete(taskReportDrafts)..where(
          (t) =>
              t.organizationId.equals(organizationId) &
              t.userId.equals(userId) &
              t.farmId.equals(farmId) &
              t.taskId.equals(taskId),
        ))
        .go();
  });
}

/// Décrit le moteur de stockage choisi par drift sur le web.
class WebStorageReport {
  WebStorageReport({required this.implementation, required this.missingFeatures});
  final String implementation;
  final List<String> missingFeatures;
}

final webStorageReport = ValueNotifier<WebStorageReport?>(null);

/// Une base par utilisateur et entreprise est prévue à l'étape 4 ; ce nom est réservé à la démo locale.
const localDatabaseName = 'fianakams_local_demo';

LocalDatabase openLocalDatabase({String name = localDatabaseName}) {
  return LocalDatabase(
    driftDatabase(
      name: name,
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
        onResult: (result) {
          webStorageReport.value = WebStorageReport(
            implementation: result.chosenImplementation.name,
            missingFeatures: result.missingFeatures.map((f) => f.name).toList(),
          );
        },
      ),
    ),
  );
}

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  final database = openLocalDatabase();
  ref.onDispose(database.close);
  return database;
});
