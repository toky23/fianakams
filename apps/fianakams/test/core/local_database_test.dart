import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show GeneratedDatabase, MigrationStrategy, Table, TableInfo, Value;
import 'package:drift/native.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:flutter_test/flutter_test.dart';

/// Reproduit exactement le schéma version 1 de `LocalDatabase` (table `storage_probes` seule)
/// afin de tester une vraie migration v1 -> v2 sur fichier SQLite.
class _V1ProbeDatabase extends GeneratedDatabase {
  _V1ProbeDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  @override
  Iterable<TableInfo<Table, Object?>> get allTables => const [];

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) async {
      await customStatement(
        'CREATE TABLE storage_probes ('
        'id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
        'label TEXT NOT NULL, '
        'created_at INTEGER NOT NULL'
        ');',
      );
    },
  );
}

void main() {
  test('écrit puis relit des lignes de diagnostic', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);

    expect(await database.countProbes(), 0);
    await database.writeProbe('a', DateTime.utc(2026, 11, 2));
    await database.writeProbe('b', DateTime.utc(2026, 11, 2));
    expect(await database.countProbes(), 2);
  });

  test('brouillon de compte rendu et photo en attente : unicité, cloisonnement et suppression en cascade', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);

    const orgA = '00000000-0000-4000-8000-000000000001';
    const orgB = '00000000-0000-4000-8000-000000000002';
    const farm1 = '00000000-0000-4000-8000-000000001001';
    const task1 = '00000000-0000-4000-8000-000000000801';
    const userA = '00000000-0000-4000-8000-000000000103';
    const userB = '00000000-0000-4000-8000-000000000104';
    final t1 = DateTime.utc(2026, 11, 2, 8, 0);
    final t2 = DateTime.utc(2026, 11, 2, 9, 30);
    final bytes = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]);

    final created = await database.upsertTaskReportDraftWithPhotos(
      draftId: 'draft-1',
      organizationId: orgA,
      farmId: farm1,
      taskId: task1,
      userId: userA,
      comment: 'Premier relevé',
      quantityNote: '30 œufs',
      now: t1,
      photos: [
        PendingTaskReportPhotosCompanion.insert(
          id: 'photo-1',
          draftId: '',
          organizationId: orgA,
          farmId: farm1,
          taskId: task1,
          userId: userA,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: bytes.length,
          bytes: bytes,
          createdAt: t1,
        ),
      ],
    );
    expect(created.id, 'draft-1');
    expect(created.syncStatus, 'local_draft');

    // Mise à jour sur place : même identifiant, aucune duplication.
    final updated = await database.upsertTaskReportDraftWithPhotos(
      draftId: 'draft-2-ignore',
      organizationId: orgA,
      farmId: farm1,
      taskId: task1,
      userId: userA,
      comment: 'Relevé complété',
      quantityNote: '42 œufs',
      now: t2,
      photos: [
        PendingTaskReportPhotosCompanion.insert(
          id: 'photo-1',
          draftId: '',
          organizationId: orgA,
          farmId: farm1,
          taskId: task1,
          userId: userA,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: bytes.length,
          bytes: bytes,
          uploadStatus: const Value('pending_upload'),
          createdAt: t1,
        ),
      ],
    );
    expect(updated.id, 'draft-1');
    expect(updated.createdAt.toUtc(), t1);
    expect(updated.updatedAt.toUtc(), t2);
    expect(updated.comment, 'Relevé complété');

    final userADrafts = await database.listTaskReportDraftRows(organizationId: orgA, userId: userA, farmIds: {farm1});
    expect(userADrafts, hasLength(1));

    // Cloisonnement strict par utilisateur et par entreprise.
    expect(await database.listTaskReportDraftRows(organizationId: orgA, userId: userB, farmIds: {farm1}), isEmpty);
    expect(await database.listTaskReportDraftRows(organizationId: orgB, userId: userA, farmIds: {farm1}), isEmpty);
    expect(await database.listPendingPhotoRows(organizationId: orgA, userId: userB, draftIds: ['draft-1']), isEmpty);

    // Un autre compte ne peut pas supprimer le brouillon de userA.
    final deletedByOther = await database.deleteTaskReportDraft(
      organizationId: orgA,
      userId: userB,
      farmId: farm1,
      taskId: task1,
    );
    expect(deletedByOther, 0);
    expect(
      await database.findTaskReportDraftRow(organizationId: orgA, userId: userA, farmId: farm1, taskId: task1),
      isNotNull,
    );

    // Suppression par le compte propriétaire : retire brouillon et photos en attente.
    final deletedByOwner = await database.deleteTaskReportDraft(
      organizationId: orgA,
      userId: userA,
      farmId: farm1,
      taskId: task1,
    );
    expect(deletedByOwner, 1);
    expect(
      await database.findTaskReportDraftRow(organizationId: orgA, userId: userA, farmId: farm1, taskId: task1),
      isNull,
    );
    expect(await database.listPendingPhotoRows(organizationId: orgA, userId: userA, draftIds: ['draft-1']), isEmpty);
  });

  test('migration v1 -> v2 sur fichier SQLite : conserve la ligne témoin et crée les nouvelles tables', () async {
    final dir = Directory.systemTemp.createTempSync('fianakams_migration_v1_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/local_v1.sqlite');

    // Crée une vraie base version 1 avec une ligne témoin dans `storage_probes`.
    final v1 = _V1ProbeDatabase(NativeDatabase(file));
    final probeEpoch = DateTime.utc(2026, 11, 2, 7, 15).millisecondsSinceEpoch ~/ 1000;
    await v1.customStatement("INSERT INTO storage_probes (label, created_at) VALUES ('temoin-v1', $probeEpoch);");
    await v1.close();

    // Ouvre la même base avec LocalDatabase v2 : déclenche onUpgrade(1 -> 2).
    final v2 = LocalDatabase(NativeDatabase(file));
    addTearDown(v2.close);

    expect(await v2.countProbes(), 1);
    final probe = await v2.select(v2.storageProbes).getSingle();
    expect(probe.label, 'temoin-v1');

    // Les tables créées par la migration acceptent un brouillon et une photo.
    final now = DateTime.utc(2026, 11, 2, 8);
    await v2.upsertTaskReportDraftWithPhotos(
      draftId: 'draft-migrated',
      organizationId: '00000000-0000-4000-8000-000000000001',
      farmId: '00000000-0000-4000-8000-000000001001',
      taskId: '00000000-0000-4000-8000-000000000801',
      userId: '00000000-0000-4000-8000-000000000103',
      comment: 'Après migration v1->v2',
      quantityNote: null,
      now: now,
      photos: [
        PendingTaskReportPhotosCompanion.insert(
          id: 'photo-migrated',
          draftId: '',
          organizationId: '00000000-0000-4000-8000-000000000001',
          farmId: '00000000-0000-4000-8000-000000001001',
          taskId: '00000000-0000-4000-8000-000000000801',
          userId: '00000000-0000-4000-8000-000000000103',
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: fictitiousPngBytes.length,
          bytes: fictitiousPngBytes,
          createdAt: now,
        ),
      ],
    );
    expect(await v2.countProbes(), 1);
    final photos = await v2.listPendingPhotoRows(
      organizationId: '00000000-0000-4000-8000-000000000001',
      userId: '00000000-0000-4000-8000-000000000103',
      draftIds: ['draft-migrated'],
    );
    expect(photos, hasLength(1));
    expect(photos.single.bytes, fictitiousPngBytes);
  });

  test('base persistante sur fichier : fermeture puis réouverture conserve brouillon et octets de la photo', () async {
    final dir = Directory.systemTemp.createTempSync('fianakams_reopen_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}/local_persist.sqlite');

    const orgId = '00000000-0000-4000-8000-000000000001';
    const farmId = '00000000-0000-4000-8000-000000001001';
    const taskId = '00000000-0000-4000-8000-000000000801';
    const userId = '00000000-0000-4000-8000-000000000103';
    final now = DateTime.utc(2026, 11, 2, 11, 0);

    final firstSession = LocalDatabase(NativeDatabase(file));
    await firstSession.upsertTaskReportDraftWithPhotos(
      draftId: 'draft-persist',
      organizationId: orgId,
      farmId: farmId,
      taskId: taskId,
      userId: userId,
      comment: 'Brouillon conservé après redémarrage',
      quantityNote: '15 plateaux',
      now: now,
      photos: [
        PendingTaskReportPhotosCompanion.insert(
          id: 'photo-persist',
          draftId: '',
          organizationId: orgId,
          farmId: farmId,
          taskId: taskId,
          userId: userId,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: fictitiousPngBytes.length,
          bytes: fictitiousPngBytes,
          createdAt: now,
        ),
      ],
    );
    await firstSession.close();

    final reopened = LocalDatabase(NativeDatabase(file));
    addTearDown(reopened.close);

    final draft = await reopened.findTaskReportDraftRow(
      organizationId: orgId,
      userId: userId,
      farmId: farmId,
      taskId: taskId,
    );
    expect(draft, isNotNull);
    expect(draft!.id, 'draft-persist');
    expect(draft.comment, 'Brouillon conservé après redémarrage');
    expect(draft.quantityNote, '15 plateaux');

    final photos = await reopened.listPendingPhotoRows(organizationId: orgId, userId: userId, draftIds: [draft.id]);
    expect(photos, hasLength(1));
    expect(photos.single.fileName, 'photo-fictive-1.png');
    expect(photos.single.mimeType, 'image/png');
    expect(photos.single.sizeBytes, fictitiousPngBytes.length);
    expect(photos.single.bytes, fictitiousPngBytes);
  });
}
