import 'dart:io';

import 'package:drift/native.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Toutes les données de ce fichier sont fictives (issues de fixtures/demo.json).

final _taskHtId = demoId('801'); // « Ramasser les œufs », Ferme Hautes Terres, assignée à employeeHt

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  testWidgets('reprise sur fichier SQLite réel : conserve brouillon et photo après fermeture/réouverture, '
      'sans doublon après sauvegarde répétée, et reste isolé au changement de compte/ferme', (tester) async {
    final dir = Directory.systemTemp.createTempSync('fianakams_draft_reopen_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final dbFile = File('${dir.path}/fianakams_local.sqlite');

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    var now = fixedNow;

    Future<ProviderContainer> mountSession({required LocalDatabase database, required String userId}) async {
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            fixtureDataProvider.overrideWith((ref) async => testFixtures),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => now),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(userId);
      await tester.pumpAndSettle();
      return container;
    }

    // 1. Session 1 (fichier SQLite réel) : employeeHt enregistre un brouillon + photo fictive.
    final firstDb = LocalDatabase(NativeDatabase(dbFile));
    await mountSession(database: firstDb, userId: employeeHt);

    final openButton = find.byKey(Key('task-report-open-$_taskHtId'));
    expect(openButton, findsOneWidget);
    await tester.ensureVisible(openButton);
    await tester.pumpAndSettle();
    await tester.tap(openButton);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('task-report-comment-field')), 'Ramassage effectué hors connexion.');
    await tester.enterText(find.byKey(const Key('task-report-quantity-field')), '38 œufs');
    await tester.tap(find.byKey(const Key('task-report-add-photo')));
    await tester.pumpAndSettle();
    expect(find.text('photo-fictive-1.png'), findsOneWidget);

    await tester.tap(find.byKey(const Key('task-report-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsOneWidget);
    expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsOneWidget);

    final firstDraftRows = await firstDb.select(firstDb.taskReportDrafts).get();
    final firstPhotoRows = await firstDb.select(firstDb.pendingTaskReportPhotos).get();
    expect(firstDraftRows, hasLength(1));
    expect(firstPhotoRows, hasLength(1));
    final originalDraftId = firstDraftRows.single.id;
    final originalPhotoId = firstPhotoRows.single.id;

    // Fermeture complète de l'interface et de la base SQLite réelle.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await firstDb.close();

    // 2. Session 2 : réouverture du même fichier SQLite sur disque dans un nouveau ProviderScope.
    now = fixedNow.add(const Duration(minutes: 20));
    final reopenedDb = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(reopenedDb.close);
    final container = await mountSession(database: reopenedDb, userId: employeeHt);

    // Le brouillon et sa photo fictive sont immédiatement restaurés dans l'écran Tâches.
    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsOneWidget);
    expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsOneWidget);
    expect(find.textContaining('Synchronisé'), findsNothing);

    // Réouverture du dialogue : les champs et la photo sont identiques, puis sauvegarde répétée.
    await tester.ensureVisible(openButton);
    await tester.pumpAndSettle();
    await tester.tap(openButton);
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byKey(const Key('task-report-comment-field'))).controller!.text,
      'Ramassage effectué hors connexion.',
    );
    expect(tester.widget<TextField>(find.byKey(const Key('task-report-quantity-field'))).controller!.text, '38 œufs');
    expect(find.text('photo-fictive-1.png'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('task-report-comment-field')), 'Ramassage vérifié après réouverture.');
    await tester.enterText(find.byKey(const Key('task-report-quantity-field')), '42 œufs');
    await tester.tap(find.byKey(const Key('task-report-save')));
    await tester.pumpAndSettle();

    // Vérifie dans les tables SQLite réelles qu'aucun doublon de brouillon ni de photo n'a été créé.
    final draftRowsAfterResave = await reopenedDb.select(reopenedDb.taskReportDrafts).get();
    final photoRowsAfterResave = await reopenedDb.select(reopenedDb.pendingTaskReportPhotos).get();
    expect(draftRowsAfterResave, hasLength(1));
    expect(photoRowsAfterResave, hasLength(1));

    final savedDraft = draftRowsAfterResave.single;
    expect(savedDraft.id, originalDraftId);
    expect(savedDraft.organizationId, orgA);
    expect(savedDraft.farmId, farmHt);
    expect(savedDraft.taskId, _taskHtId);
    expect(savedDraft.userId, employeeHt);
    expect(savedDraft.comment, 'Ramassage vérifié après réouverture.');
    expect(savedDraft.quantityNote, '42 œufs');
    expect(savedDraft.syncStatus, 'local_draft');
    expect(savedDraft.createdAt.toUtc(), fixedNow);
    expect(savedDraft.updatedAt.toUtc(), now);

    final savedPhoto = photoRowsAfterResave.single;
    expect(savedPhoto.id, originalPhotoId);
    expect(savedPhoto.draftId, originalDraftId);
    expect(savedPhoto.fileName, 'photo-fictive-1.png');
    expect(savedPhoto.mimeType, 'image/png');
    expect(savedPhoto.sizeBytes, fictitiousPngBytes.length);
    expect(savedPhoto.bytes, equals(fictitiousPngBytes));
    expect(savedPhoto.uploadStatus, 'pending_upload');

    // 3. Isolation au changement de compte/ferme via le chemin réel (TasksScreen + LocalBackend + Drift).
    // 3a. Employée d'une autre ferme (Côte Est) : ne voit ni la tâche Hautes Terres ni le brouillon.
    container.read(demoUserProvider.notifier).select(employeeCe);
    await tester.pumpAndSettle();
    expect(find.text('Ramasser les œufs'), findsNothing);
    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsNothing);
    expect(find.byKey(Key('task-report-open-$_taskHtId')), findsNothing);

    final repo = TaskReportDraftsRepository(reopenedDb);
    final taskHt = TaskItem.fromJson(
      items(
        backendFor(employeeHt).get('/v1/organizations/$orgA/farms/$farmHt/tasks'),
      ).firstWhere((t) => t['id'] == _taskHtId),
    );
    expect(await repo.listForScope(organizationId: orgA, userId: employeeCe, farmIds: {farmCe}), isEmpty);
    expect(await repo.listForScope(organizationId: orgA, userId: employeeCe, farmIds: {farmHt}), isEmpty);
    expect(await repo.getForTask(task: taskHt, userId: employeeCe), isNull);

    // 3b. Responsable des deux fermes sur Hautes Terres : voit la tâche mais pas le brouillon privé de l'employé.
    container.read(demoUserProvider.notifier).select(managerHtCe);
    await tester.pumpAndSettle();
    container.read(farmSelectionProvider.notifier).select(farmHt);
    await tester.pumpAndSettle();
    expect(find.text('Ramasser les œufs'), findsOneWidget);
    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsNothing);
    expect(find.byKey(Key('task-report-open-$_taskHtId')), findsNothing);
    expect(await repo.listForScope(organizationId: orgA, userId: managerHtCe, farmIds: {farmHt}), isEmpty);

    // 3c. Retour sur l'employé affecté : le brouillon et sa photo restent intacts sur disque.
    container.read(demoUserProvider.notifier).select(employeeHt);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
