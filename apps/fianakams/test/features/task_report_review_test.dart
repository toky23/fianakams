import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/local/local_backend.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/domain/task_report_review.dart';
import 'package:fianakams/features/tasks/presentation/task_report_review_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Toutes les données de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _taskHtId = demoId('801');
final _photoId = demoId('9701');

class _MemoryReviewAdapter implements HttpClientAdapter {
  _MemoryReviewAdapter(this.respond);
  final ResponseBody Function(RequestOptions options) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<List<int>>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _jsonBody(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  setUpAll(() async {
    await initializeDateFormatting('fr');
  });

  test('canReviewTaskReportsProvider est désactivé en local, remote et local-api non loopback', () {
    for (final config in [
      const AppConfig.local(),
      AppConfig.resolve(
        rawMode: 'remote',
        rawApiBaseUrl: 'https://api.exemple.org',
        isRelease: true,
        rawCognitoHost: 'connexion.exemple.org',
        rawCognitoClientId: 'client123',
      ),
      AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: 'http://192.168.1.50:3000', isRelease: false),
    ]) {
      final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(config)]);
      addTearDown(container.dispose);
      expect(container.read(canReviewTaskReportsProvider), isFalse);
      expect(container.read(taskReportReviewRepositoryProvider), isNull);
    }
  });

  test('validateTaskReportReviewNote impose un motif non vide uniquement pour la demande de correction', () {
    expect(validateTaskReportReviewNote(decision: TaskReportValidationStatus.rejected, rawNote: '   '), isNotNull);
    expect(
      validateTaskReportReviewNote(decision: TaskReportValidationStatus.rejected, rawNote: 'Préciser le lot.'),
      isNull,
    );
    expect(validateTaskReportReviewNote(decision: TaskReportValidationStatus.validated, rawNote: ''), isNull);
  });

  testWidgets('UI localApi : aucun accès employé, validation bloquée si photo en attente, '
      'puis validation datée et attribuée au responsable', (tester) async {
    var photoStatus = 'pending_upload';
    var taskStatus = 'submitted';
    Map<String, dynamic> report = {
      'id': demoId('9801'),
      'organizationId': _orgA,
      'farmId': _farmHt,
      'taskId': _taskHtId,
      'authorUserId': employeeHt,
      'comment': 'Collecte réalisée sur bâtiment A.',
      'quantityNote': '48 œufs',
      'photos': [
        {
          'id': _photoId,
          'storageKey': 'org/$_orgA/farms/$_farmHt/tasks/$_taskHtId/attachments/$_photoId',
          'fileName': 'collecte-fictive.png',
          'mimeType': 'image/png',
          'sizeBytes': 68,
          'status': photoStatus,
        },
      ],
      'validationStatus': 'submitted',
      'submittedAt': fixedNow.toUtc().toIso8601String(),
      'reviewedByUserId': null,
      'reviewedAt': null,
      'reviewNote': null,
    };
    var reviewCalls = 0;

    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
      ..httpClientAdapter = _MemoryReviewAdapter((options) {
        final path = options.uri.path;
        final userId = options.headers[localUserHeader] as String? ?? employeeHt;
        if (path == '/v1/health') return _jsonBody(200, {'status': 'ok'});
        if (path.endsWith('/reports') && options.method == 'GET') {
          report = {
            ...report,
            'photos': [
              {...(report['photos'] as List).first as Map<String, dynamic>, 'status': photoStatus},
            ],
          };
          return _jsonBody(200, {
            'items': [report],
          });
        }
        if (path.endsWith('/reports/review') && options.method == 'POST') {
          reviewCalls += 1;
          final payload = options.data as Map<String, dynamic>;
          report = {
            ...report,
            'validationStatus': payload['decision'],
            'reviewedByUserId': userId,
            'reviewedAt': fixedNow.add(const Duration(minutes: 10)).toUtc().toIso8601String(),
            'reviewNote': payload['reviewNote'],
          };
          taskStatus = payload['decision'] == 'validated' ? 'done' : 'in_progress';
          return _jsonBody(200, report);
        }
        final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
        final data = local.get(path, query: options.uri.queryParameters);
        if (path.endsWith('/tasks') && data['items'] is List) {
          for (final item in (data['items'] as List).whereType<Map<String, dynamic>>()) {
            if (item['id'] == _taskHtId) item['status'] = taskStatus;
          }
        }
        return _jsonBody(200, data);
      });

    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);

    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final localApiConfig = AppConfig.resolve(
      rawMode: 'local-api',
      rawApiBaseUrl: 'http://127.0.0.1:3000',
      isRelease: false,
    );

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(localApiConfig),
          apiClientProvider.overrideWith((ref) {
            apiDio.options.headers[localUserHeader] = ref.watch(demoUserProvider);
            return ApiClient(apiDio);
          }),
          localLatencyProvider.overrideWithValue(Duration.zero),
          fixtureDataProvider.overrideWith((ref) async => testFixtures),
          localDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => fixedNow),
        ],
        child: const MaterialApp(home: TasksScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));

    // 1. Employé : aucun bouton d'examen/validation n'est proposé.
    container.read(demoUserProvider.notifier).select(employeeHt);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('task-report-review-open-$_taskHtId')), findsNothing);

    // 2. Responsable autorisé : bouton « Examiner » affiché sur la ferme Hautes Terres.
    container.read(demoUserProvider.notifier).select(managerHtCe);
    container.read(farmSelectionProvider.notifier).select(_farmHt);
    await tester.pumpAndSettle();
    final reviewBtn = find.byKey(Key('task-report-review-open-$_taskHtId'));
    expect(reviewBtn, findsOneWidget);
    await tester.ensureVisible(reviewBtn);
    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();

    // Photo encore en attente -> avertissement affiché, mention métadonnées seules explicite, et bouton « Valider le compte rendu » désactivé.
    expect(find.byKey(const Key('task-report-review-pending-photos-warning')), findsOneWidget);
    expect(find.byKey(const Key('task-report-review-photos-metadata-only-note')), findsOneWidget);
    expect(find.textContaining('les images ne sont pas encore consultables'), findsOneWidget);
    expect(find.text('collecte-fictive.png'), findsOneWidget);
    final validateBtn = tester.widget<FilledButton>(find.byKey(const Key('task-report-review-validate')));
    expect(validateBtn.onPressed, isNull);

    // 3. Une fois la photo confirmée (`ready`), la validation devient possible et enregistre la décision datée.
    await tester.tap(find.byKey(const Key('task-report-review-close')));
    await tester.pumpAndSettle();

    photoStatus = 'ready';
    await tester.tap(reviewBtn);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('task-report-review-pending-photos-warning')), findsNothing);
    await tester.enterText(find.byKey(const Key('task-report-review-note-field')), 'Quantité et photo vérifiées.');
    await tester.tap(find.byKey(const Key('task-report-review-validate')));
    await tester.pumpAndSettle();

    expect(reviewCalls, 1);
    expect(find.byKey(const Key('task-report-review-decision-summary')), findsOneWidget);
    expect(find.textContaining('Décision enregistrée : Validé'), findsOneWidget);
    expect(find.textContaining('Quantité et photo vérifiées.'), findsOneWidget);
  });

  testWidgets(
    'UI localApi : rejet motivé -> correction & renvoi révision 2 -> historique immuable -> validation ciblée, sans fuite au changement de profil',
    (tester) async {
      var taskStatus = 'submitted';
      Map<String, dynamic> report = {
        'id': demoId('9802'),
        'revision': 1,
        'organizationId': _orgA,
        'farmId': _farmHt,
        'taskId': _taskHtId,
        'authorUserId': employeeHt,
        'comment': 'Nettoyage partiel.',
        'quantityNote': null,
        'photos': const <Object>[],
        'validationStatus': 'submitted',
        'submittedAt': fixedNow.toUtc().toIso8601String(),
        'reviewedByUserId': null,
        'reviewedAt': null,
        'reviewNote': null,
        'previousRevisions': const <Object>[],
      };
      var reviewCalls = 0;
      var resubmitCalls = 0;
      int? lastSubmittedPreviousRevision;
      int? lastReviewedRevision;

      final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
        ..httpClientAdapter = _MemoryReviewAdapter((options) {
          final path = options.uri.path;
          final userId = options.headers[localUserHeader] as String? ?? managerHtCe;
          if (path == '/v1/health') return _jsonBody(200, {'status': 'ok'});
          if (path.endsWith('/reports') && options.method == 'GET') {
            return _jsonBody(200, {
              'items': [report],
            });
          }
          if (path.endsWith('/reports') && options.method == 'POST') {
            resubmitCalls += 1;
            final payload = options.data as Map<String, dynamic>;
            lastSubmittedPreviousRevision = payload['previousRevision'] as int?;
            final archived = {
              'id': report['id'],
              'revision': report['revision'],
              'authorUserId': report['authorUserId'],
              'comment': report['comment'],
              'quantityNote': report['quantityNote'],
              'photos': report['photos'],
              'validationStatus': 'rejected',
              'submittedAt': report['submittedAt'],
              'reviewedByUserId': report['reviewedByUserId'],
              'reviewedAt': report['reviewedAt'],
              'reviewNote': report['reviewNote'],
            };
            report = {
              'id': demoId('9803'),
              'revision': (report['revision'] as int) + 1,
              'organizationId': _orgA,
              'farmId': _farmHt,
              'taskId': _taskHtId,
              'authorUserId': userId,
              'comment': payload['comment'],
              'quantityNote': payload['quantityNote'],
              'photos': const <Object>[],
              'validationStatus': 'submitted',
              'submittedAt': fixedNow.add(const Duration(minutes: 10)).toUtc().toIso8601String(),
              'reviewedByUserId': null,
              'reviewedAt': null,
              'reviewNote': null,
              'previousRevisions': [archived],
            };
            taskStatus = 'submitted';
            return _jsonBody(201, report);
          }
          if (path.endsWith('/reports/review') && options.method == 'POST') {
            reviewCalls += 1;
            final payload = options.data as Map<String, dynamic>;
            lastReviewedRevision = payload['revision'] as int?;
            final decision = payload['decision'] as String;
            report = {
              ...report,
              'validationStatus': decision,
              'reviewedByUserId': userId,
              'reviewedAt': fixedNow.add(Duration(minutes: 5 * reviewCalls)).toUtc().toIso8601String(),
              'reviewNote': payload['reviewNote'],
            };
            taskStatus = decision == 'validated' ? 'done' : 'in_progress';
            return _jsonBody(200, report);
          }
          final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
          final data = local.get(path, query: options.uri.queryParameters);
          if (path.endsWith('/tasks') && data['items'] is List) {
            for (final item in (data['items'] as List).whereType<Map<String, dynamic>>()) {
              if (item['id'] == _taskHtId) item['status'] = taskStatus;
            }
          }
          return _jsonBody(200, data);
        });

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
              AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: 'http://127.0.0.1:3000', isRelease: false),
            ),
            apiClientProvider.overrideWith((ref) {
              apiDio.options.headers[localUserHeader] = ref.watch(demoUserProvider);
              return ApiClient(apiDio);
            }),
            localLatencyProvider.overrideWithValue(Duration.zero),
            fixtureDataProvider.overrideWith((ref) async => testFixtures),
            localDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(managerHtCe);
      container.read(farmSelectionProvider.notifier).select(_farmHt);
      await tester.pumpAndSettle();

      final reviewBtn = find.byKey(Key('task-report-review-open-$_taskHtId'));
      await tester.ensureVisible(reviewBtn);
      await tester.pumpAndSettle();
      await tester.tap(reviewBtn);
      await tester.pumpAndSettle();

      // Sans motif -> erreur de validation locale, aucun appel serveur.
      await tester.tap(find.byKey(const Key('task-report-review-reject')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-review-error')), findsOneWidget);
      expect(reviewCalls, 0);

      // Avec motif -> demande de correction enregistrée, sans prétendre livrer la resoumission.
      await tester.enterText(
        find.byKey(const Key('task-report-review-note-field')),
        'Préciser le bâtiment nettoyé et le nombre de sacs.',
      );
      await tester.tap(find.byKey(const Key('task-report-review-reject')));
      await tester.pumpAndSettle();

      expect(reviewCalls, 1);
      expect(lastReviewedRevision, 1);
      expect(find.textContaining('Décision enregistrée : Correction demandée'), findsOneWidget);
      expect(find.textContaining('peut corriger et renvoyer une nouvelle révision'), findsOneWidget);

      // Changement de profil vers un employé pendant que le dialogue est ouvert -> fermeture immédiate.
      container.read(demoUserProvider.notifier).select(employeeHt);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-review-dialog')), findsNothing);

      // L'employé assigné ouvre son espace sur la tâche repassée « En cours » :
      // il voit le motif du retour et peut corriger et renvoyer la révision 2.
      final employeeOpenBtn = find.byKey(Key('task-report-open-$_taskHtId'));
      await tester.ensureVisible(employeeOpenBtn);
      await tester.pumpAndSettle();
      await tester.tap(employeeOpenBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-assignee-correction-notice')), findsOneWidget);
      expect(find.textContaining('Préciser le bâtiment nettoyé et le nombre de sacs.'), findsOneWidget);
      expect(find.textContaining('Renvoyer la révision 2'), findsOneWidget);
      expect(find.byKey(const Key('task-report-queue-sync')), findsOneWidget);

      // Changement de périmètre vers un autre employé : fermeture immédiate et aucune fuite de motif dans l'UI.
      container.read(demoUserProvider.notifier).select(employeeCe);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);
      expect(find.textContaining('Préciser le bâtiment nettoyé et le nombre de sacs.'), findsNothing);

      // Retour sur l'employé assigné : saisie de la correction et renvoi de la révision 2.
      container.read(demoUserProvider.notifier).select(employeeHt);
      container.read(farmSelectionProvider.notifier).select(_farmHt);
      await tester.pumpAndSettle();
      await tester.ensureVisible(employeeOpenBtn);
      await tester.pumpAndSettle();
      await tester.tap(employeeOpenBtn);
      await tester.pumpAndSettle();

      await tester.enterText(
        find.byKey(const Key('task-report-comment-field')),
        'Bâtiment B nettoyé intégralement, 4 sacs évacués.',
      );
      await tester.tap(find.byKey(const Key('task-report-queue-sync')));
      await tester.pumpAndSettle();

      expect(resubmitCalls, 1);
      expect(lastSubmittedPreviousRevision, 1);

      // Retour sur le responsable : la révision 2 et l'historique immuable de la révision 1 sont visibles,
      // et la validation cible explicitement la révision 2.
      container.read(demoUserProvider.notifier).select(managerHtCe);
      container.read(farmSelectionProvider.notifier).select(_farmHt);
      await tester.pumpAndSettle();
      await tester.ensureVisible(reviewBtn);
      await tester.pumpAndSettle();
      await tester.tap(reviewBtn);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-review-revision')), findsOneWidget);
      expect(find.text('Révision 2'), findsOneWidget);
      expect(find.byKey(const Key('task-report-review-history')), findsOneWidget);
      expect(find.byKey(const Key('task-report-review-history-rev-1')), findsOneWidget);
      expect(find.textContaining('Préciser le bâtiment nettoyé et le nombre de sacs.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('task-report-review-note-field')), 'Correction vérifiée.');
      await tester.tap(find.byKey(const Key('task-report-review-validate')));
      await tester.pumpAndSettle();

      expect(reviewCalls, 2);
      expect(lastReviewedRevision, 2);
      expect(find.textContaining('Décision enregistrée : Validé'), findsOneWidget);
    },
  );
}
