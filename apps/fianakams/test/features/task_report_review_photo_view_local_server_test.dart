import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/data/task_report_review_repository.dart';
import 'package:fianakams/features/tasks/domain/task_report_review.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Test widget d'intégration réelle contre le vrai serveur local Node.js (`backend/src/local/server.ts`).
// Toutes les données et photos de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _taskHt1 = demoId('801');
final _photoRev1Id = demoId('9721');
final _photoRev2Id = demoId('9722');

Directory _repoRoot() => Directory.current.parent.parent;

bool _hasLocalNodeBackend() => File('${_repoRoot().path}/node_modules/.bin/tsx').existsSync();

Future<int> _pickFreePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<(Process, Uri)> _startRealLocalBackendServer() async {
  final port = await _pickFreePort();
  final process = await Process.start(
    'npm',
    ['run', 'start:local', '--workspace', 'backend'],
    workingDirectory: _repoRoot().path,
    environment: {'FIANAKAMS_MODE': 'local', 'PORT': '$port'},
  );
  process.stdout.transform(utf8.decoder).listen((_) {});
  process.stderr.transform(utf8.decoder).listen((_) {});

  final baseUrl = Uri.parse('http://127.0.0.1:$port');
  final dio = Dio(BaseOptions(baseUrl: baseUrl.toString()));
  final deadline = DateTime.now().add(const Duration(seconds: 20));
  while (DateTime.now().isBefore(deadline)) {
    try {
      final res = await dio.get<Object?>('/v1/health');
      if (res.statusCode == 200) {
        dio.close();
        return (process, baseUrl);
      }
    } catch (_) {
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
  dio.close();
  process.kill(ProcessSignal.sigkill);
  throw StateError('Le serveur local Node.js n’a pas démarré à temps sur $baseUrl.');
}

Future<void> _stopServer(Process process) async {
  process.kill(ProcessSignal.sigterm);
  await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
}

Future<void> _pumpUntilFound(
  WidgetTester tester,
  Finder finder, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isNotEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  await tester.pump(const Duration(milliseconds: 50));
}

Future<void> _pumpUntilGone(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 5)}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.pump(const Duration(milliseconds: 50));
    if (finder.evaluate().isEmpty) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
  await tester.pump(const Duration(milliseconds: 50));
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  testWidgets(
    'vrai point d’entrée TasksScreen + serveur local réel : consultation en mémoire des photos confirmées, droits, changement de révision et nettoyage au changement de contexte',
    skip: !_hasLocalNodeBackend(),
    (tester) async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      late final Process process;
      late final Uri origin;
      await tester.runAsync(() async {
        final started = await _startRealLocalBackendServer();
        process = started.$1;
        origin = started.$2;
      });
      addTearDown(() => _stopServer(process));

      final employeeApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeHt});
      final managerApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: managerHtCe});
      final otherEmployeeApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeCe});
      final otherOrgApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: adminB});

      final managerReviewRepo = TaskReportReviewRepository(managerApi);
      final otherEmployeeRepo = TaskReportReviewRepository(otherEmployeeApi);
      final otherOrgRepo = TaskReportReviewRepository(otherOrgApi);

      final reportPath = '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHt1/reports';

      await tester.runAsync(() async {
        // 1. L'employé soumet rev 1 avec une photo fictive PNG (encore pending_upload).
        await employeeApi.postJson(
          reportPath,
          headers: {'Idempotency-Key': 'real-view-photo-rev1'},
          body: {
            'comment': 'Collecte réalisée avec preuve photo rev 1.',
            'quantityNote': '52 œufs',
            'photos': [
              {
                'id': _photoRev1Id,
                'fileName': 'preuve-fictive-rev1.png',
                'mimeType': 'image/png',
                'sizeBytes': fictitiousPngBytes.length,
              },
            ],
          },
        );

        // Avant confirmation (`pending_upload`) -> refus 409 ConflictFailure.
        await expectLater(
          managerReviewRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 1,
          ),
          throwsA(isA<ConflictFailure>()),
        );

        // 2. Transfert binaire réel + confirmation (`ready`) sur le serveur local.
        final grant = await employeeApi.postJson('$reportPath/attachments/$_photoRev1Id/upload-url');
        final upload = grant['upload'] as Map<String, dynamic>;
        final uploadHeaders = (upload['headers'] as Map).map((k, v) => MapEntry('$k', '$v'));
        await employeeApi.putBinary(
          Uri.parse(upload['url'] as String),
          bytes: fictitiousPngBytes,
          headers: uploadHeaders,
        );
        await employeeApi.postJson('$reportPath/attachments/$_photoRev1Id/confirm');

        // 3. Autorisations et cohérence de révision côté serveur :
        //    - autre employé hors ferme -> 404 NotFoundFailure
        //    - autre organisation -> 404 NotFoundFailure
        //    - révision obsolète (expectedRevision: 2) -> 409 ConflictFailure
        await expectLater(
          otherEmployeeRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 1,
          ),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          otherOrgRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 1,
          ),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          managerReviewRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 2,
          ),
          throwsA(isA<ConflictFailure>()),
        );
      });

      // 4. Vrai point d'entrée utilisateur `TasksScreen` branché sur le vrai serveur local Node.js.
      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: origin.toString(), isRelease: false),
            ),
            localDatabaseProvider.overrideWithValue(db),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(managerHtCe);
      container.read(farmSelectionProvider.notifier).select(_farmHt);

      final reviewBtn = find.byKey(Key('task-report-review-open-$_taskHt1'));
      await _pumpUntilFound(tester, reviewBtn);
      expect(reviewBtn, findsOneWidget);
      await tester.ensureVisible(reviewBtn);
      await tester.tap(reviewBtn);

      // Clic sur « Voir la photo » -> télécharge réellement l'image fictive en mémoire et l'affiche.
      final viewBtn = find.byKey(Key('task-report-review-photo-view-$_photoRev1Id'));
      await _pumpUntilFound(tester, viewBtn);
      expect(viewBtn, findsOneWidget);
      await tester.ensureVisible(viewBtn);
      await tester.tap(viewBtn);

      final photoImg = find.byKey(Key('task-report-review-photo-image-$_photoRev1Id'));
      await _pumpUntilFound(tester, photoImg);
      expect(photoImg, findsOneWidget);
      final rev1Provider = tester.widget<Image>(photoImg).image;
      expect(find.byKey(Key('task-report-review-photo-hide-$_photoRev1Id')), findsOneWidget);

      // Aucune persistance client dans SQLite pour le responsable.
      final draftsRepo = TaskReportDraftsRepository(db);
      final persisted = await tester.runAsync(
        () => draftsRepo.listForScope(organizationId: _orgA, userId: managerHtCe, farmIds: {_farmHt}),
      );
      expect(persisted, isEmpty);

      // 5. Changement de profil -> fermeture immédiate du dialogue, disparition de l'image et éviction du cache Flutter.
      container.read(demoUserProvider.notifier).select(employeeCe);
      await _pumpUntilGone(tester, find.byKey(const Key('task-report-review-dialog')));

      expect(find.byKey(const Key('task-report-review-dialog')), findsNothing);
      expect(find.byKey(Key('task-report-review-photo-image-$_photoRev1Id')), findsNothing);
      expect(PaintingBinding.instance.imageCache.containsKey(rev1Provider), isFalse);

      // 6. Changement de révision côté serveur : demande de correction + resoumission rev 2.
      //    La photo archivée rev 1 n'est plus téléchargeable (404) ; seule la photo ready de rev 2 est consultable.
      await tester.runAsync(() async {
        await managerReviewRepo.reviewReport(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          decision: TaskReportValidationStatus.rejected,
          reviewNote: 'Merci d’envoyer une photo plus nette en révision 2.',
          expectedRevision: 1,
        );
        await employeeApi.postJson(
          reportPath,
          headers: {'Idempotency-Key': 'real-view-photo-rev2'},
          body: {
            'comment': 'Collecte corrigée rev 2.',
            'quantityNote': '54 œufs',
            'previousRevision': 1,
            'photos': [
              {
                'id': _photoRev2Id,
                'fileName': 'preuve-fictive-rev2.png',
                'mimeType': 'image/png',
                'sizeBytes': fictitiousPngBytes.length,
              },
            ],
          },
        );
        final grant2 = await employeeApi.postJson('$reportPath/attachments/$_photoRev2Id/upload-url');
        final upload2 = grant2['upload'] as Map<String, dynamic>;
        final uploadHeaders2 = (upload2['headers'] as Map).map((k, v) => MapEntry('$k', '$v'));
        await employeeApi.putBinary(
          Uri.parse(upload2['url'] as String),
          bytes: fictitiousPngBytes,
          headers: uploadHeaders2,
        );
        await employeeApi.postJson('$reportPath/attachments/$_photoRev2Id/confirm');

        // Photo archivée de rev 1 avec révision obsolète (expectedRevision: 1) -> 409 ConflictFailure
        // (la révision du rapport autorisé est vérifiée AVANT la recherche de photoId).
        await expectLater(
          managerReviewRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 1,
          ),
          throwsA(isA<ConflictFailure>()),
        );

        // Photo archivée de rev 1 avec révision courante (expectedRevision: 2) -> 404 NotFoundFailure.
        await expectLater(
          managerReviewRepo.fetchPhotoBytes(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            photoId: _photoRev1Id,
            expectedRevision: 2,
          ),
          throwsA(isA<NotFoundFailure>()),
        );
      });

      // Retour sur le responsable : révision 2 affichée, photo rev 2 consultable, rev 1 en archive sans bouton Voir.
      container.read(demoUserProvider.notifier).select(managerHtCe);
      container.read(farmSelectionProvider.notifier).select(_farmHt);

      final reviewBtnRev2 = find.byKey(Key('task-report-review-open-$_taskHt1'));
      await _pumpUntilFound(tester, reviewBtnRev2);
      expect(reviewBtnRev2, findsOneWidget);
      await tester.ensureVisible(reviewBtnRev2);
      await tester.tap(reviewBtnRev2);

      final viewRev2Btn = find.byKey(Key('task-report-review-photo-view-$_photoRev2Id'));
      await _pumpUntilFound(tester, viewRev2Btn);
      expect(find.byKey(Key('task-report-review-photo-view-$_photoRev1Id')), findsNothing);
      expect(viewRev2Btn, findsOneWidget);
      await tester.ensureVisible(viewRev2Btn);
      await tester.tap(viewRev2Btn);

      final photoRev2Img = find.byKey(Key('task-report-review-photo-image-$_photoRev2Id'));
      await _pumpUntilFound(tester, photoRev2Img);
      expect(photoRev2Img, findsOneWidget);
      final rev2Provider = tester.widget<Image>(photoRev2Img).image;

      await tester.tap(find.byKey(const Key('task-report-review-close')));
      await _pumpUntilGone(tester, find.byKey(const Key('task-report-review-dialog')));
      expect(PaintingBinding.instance.imageCache.containsKey(rev2Provider), isFalse);

      // Laisse expirer les timers idle keep-alive (3 s) de dart:io HttpClient avant la fin du test.
      await tester.pump(const Duration(seconds: 4));
    },
  );
}
