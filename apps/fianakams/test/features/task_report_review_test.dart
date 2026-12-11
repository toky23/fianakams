import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/api/binary_put_transport.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/local/local_backend.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_review_repository.dart';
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

    // Photo encore en attente -> avertissement affiché, aucun bouton « Voir la photo », et bouton « Valider le compte rendu » désactivé.
    expect(find.byKey(const Key('task-report-review-pending-photos-warning')), findsOneWidget);
    expect(find.byKey(const Key('task-report-review-photos-metadata-only-note')), findsOneWidget);
    expect(
      find.textContaining('Les photos en attente et les archives restent en métadonnées uniquement'),
      findsOneWidget,
    );
    expect(find.byKey(Key('task-report-review-photo-view-${demoId('9801')}')), findsNothing);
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

  test(
    'ApiClient.getBinary refuse les origines hors loopback, les redirections 3xx et ne transfère aucun jeton',
    () async {
      Map<String, dynamic>? seenHeaders;
      final binaryDio = Dio()
        ..httpClientAdapter = _MemoryReviewAdapter((options) {
          seenHeaders = options.headers;
          return ResponseBody.fromString(
            '',
            302,
            headers: {
              'location': ['http://127.0.0.1:4999/other'],
            },
          );
        });
      final api = ApiClient(
        Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000', headers: {'authorization': 'Bearer secret-token'})),
        binaryDio: binaryDio,
      );

      // Origine distante ou userInfo -> ServerFailure immédiat sans requête.
      await expectLater(
        api.getBinary(Uri.parse('https://example.com/photo.png'), maxBytes: 1024),
        throwsA(isA<ServerFailure>()),
      );
      await expectLater(
        api.getBinary(Uri.parse('http://user:pass@127.0.0.1:4555/photo.png'), maxBytes: 1024),
        throwsA(isA<ServerFailure>()),
      );
      expect(seenHeaders, isNull);

      // Redirection HTTP 302 -> refusée et aucun en-tête d'auth transmis sur le client binaire.
      await expectLater(
        api.getBinary(Uri.parse('http://127.0.0.1:4555/photo.png'), maxBytes: 1024),
        throwsA(isA<AppFailure>()),
      );
      expect(seenHeaders?['authorization'], isNull);
      expect(seenHeaders?[localUserHeader], isNull);
    },
  );

  test(
    'ApiClient.getBinary borne le flux avant accumulation, annule sur dépassement et convertit une coupure après en-têtes en AppFailure',
    () async {
      // 1. Content-Length > maxBytes -> rejeté avant lecture du corps.
      var contentLengthStreamCancelled = false;
      final contentLengthController = StreamController<Uint8List>(onCancel: () => contentLengthStreamCancelled = true);
      final dioOverContentLength = Dio()
        ..httpClientAdapter = _MemoryReviewAdapter((_) {
          return ResponseBody(
            contentLengthController.stream,
            200,
            headers: {
              'content-length': ['2048'],
            },
          );
        });
      final api1 = ApiClient(Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000')), binaryDio: dioOverContentLength);
      await expectLater(
        api1.getBinary(Uri.parse('http://127.0.0.1:4555/photo.png'), maxBytes: 512),
        throwsA(isA<ServerFailure>()),
      );
      expect(contentLengthStreamCancelled, isTrue);

      // 2. Flux sans Content-Length qui dépasse maxBytes -> interrompu et annulé dès le morceau fautif.
      var chunkedCancelled = false;
      var emittedChunks = 0;
      late final StreamController<Uint8List> chunkedController;
      chunkedController = StreamController<Uint8List>(
        onListen: () {
          emittedChunks += 1;
          chunkedController.add(Uint8List(40));
          emittedChunks += 1;
          chunkedController.add(Uint8List(40)); // 80 > 64 -> doit stopper et annuler immédiatement
        },
        onCancel: () => chunkedCancelled = true,
      );
      final dioChunkedOver = Dio()
        ..httpClientAdapter = _MemoryReviewAdapter((_) => ResponseBody(chunkedController.stream, 200));
      final api2 = ApiClient(Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000')), binaryDio: dioChunkedOver);
      await expectLater(
        api2.getBinary(Uri.parse('http://127.0.0.1:4555/photo.png'), maxBytes: 64),
        throwsA(isA<ServerFailure>()),
      );
      expect(chunkedCancelled, isTrue);
      expect(emittedChunks, 2);

      // 3. Coupure après en-têtes (erreur socket au milieu du flux) -> NetworkFailure (AppFailure).
      final dropController = StreamController<Uint8List>();
      dropController
        ..add(Uint8List.fromList([1, 2, 3, 4]))
        ..addError(const SocketException('Connexion interrompue après en-têtes'));
      unawaited(dropController.close());
      final dioDrop = Dio()..httpClientAdapter = _MemoryReviewAdapter((_) => ResponseBody(dropController.stream, 200));
      final api3 = ApiClient(Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000')), binaryDio: dioDrop);
      await expectLater(
        api3.getBinary(Uri.parse('http://127.0.0.1:4555/photo.png'), maxBytes: 1024),
        throwsA(isA<NetworkFailure>()),
      );

      // 4. Annulation en vol via BinaryRequestCancelToken -> annule le flux et lève NetworkFailure.
      var cancelStreamCancelled = false;
      final cancelController = StreamController<Uint8List>(onCancel: () => cancelStreamCancelled = true);
      final dioCancel = Dio()
        ..httpClientAdapter = _MemoryReviewAdapter((_) => ResponseBody(cancelController.stream, 200));
      final api4 = ApiClient(Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000')), binaryDio: dioCancel);
      final token = BinaryRequestCancelToken();
      final future = api4.getBinary(Uri.parse('http://127.0.0.1:4555/photo.png'), maxBytes: 1024, cancelToken: token);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      token.cancel();
      await expectLater(future, throwsA(isA<NetworkFailure>()));
      expect(cancelStreamCancelled, isTrue);
    },
  );

  test(
    'TaskReportReviewRepository.fetchPhotoBytes vérifie le contexte entre download-url et getBinary et borne selon la taille annoncée',
    () async {
      var contextValid = true;
      var binaryCalls = 0;
      int? seenMaxBytes;

      final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
        ..httpClientAdapter = _MemoryReviewAdapter((options) {
          // Simule un changement de contexte pendant la requête download-url.
          contextValid = false;
          return ResponseBody.fromString(
            jsonEncode({
              'photo': {
                'id': _photoId,
                'fileName': 'preuve.png',
                'mimeType': 'image/png',
                'sizeBytes': fictitiousPngBytes.length,
                'status': 'ready',
                'storageKey': 'orgs/$_orgA/farms/$_farmHt/tasks/$_taskHtId/revisions/1/attachments/$_photoId.png',
                'createdAt': '2026-04-19T12:00:00Z',
              },
              'download': {
                'method': 'GET',
                'url': 'http://127.0.0.1:4555/attachments/$_photoId',
                'expiresAt': '2026-04-19T12:05:00Z',
              },
            }),
            200,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
        });

      final api = ApiClient(
        apiDio,
        webBinaryGet: ({required url, required maxBytes, cancelToken}) async {
          binaryCalls += 1;
          seenMaxBytes = maxBytes;
          return fictitiousPngBytes;
        },
      );
      final repo = TaskReportReviewRepository(api);

      // Changement de contexte entre download-url et getBinary -> getBinary jamais appelé.
      await expectLater(
        repo.fetchPhotoBytes(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHtId,
          photoId: _photoId,
          expectedRevision: 1,
          isContextValid: () => contextValid,
        ),
        throwsA(isA<NetworkFailure>()),
      );
      expect(binaryCalls, 0);

      // Quand le contexte reste valide, maxBytes est borné à la taille annoncée (et <= plafond produit).
      final bytes = await repo.fetchPhotoBytes(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHtId,
        photoId: _photoId,
        expectedRevision: 1,
        isContextValid: () => true,
      );
      expect(binaryCalls, 1);
      expect(seenMaxBytes, fictitiousPngBytes.length);
      expect(bytes, fictitiousPngBytes);
    },
  );

  testWidgets(
    'UI localApi : éviction du cache Flutter au masquage/fermeture/changement de contexte, et nettoyage du chargement après coupure réseau',
    (tester) async {
      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      PaintingBinding.instance.imageCache.clear();
      PaintingBinding.instance.imageCache.clearLiveImages();

      var failNextBinaryWithDrop = false;
      final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
        ..httpClientAdapter = _MemoryReviewAdapter((options) {
          final path = options.uri.path;
          final userId = options.headers[localUserHeader] as String? ?? employeeHt;
          if (path == '/v1/health') return _jsonBody(200, {'status': 'ok'});
          if (path.endsWith('/reports/attachments/$_photoId/download-url')) {
            return _jsonBody(200, {
              'photo': {
                'id': _photoId,
                'fileName': 'preuve.png',
                'mimeType': 'image/png',
                'sizeBytes': fictitiousPngBytes.length,
                'status': 'ready',
                'storageKey': 'orgs/$_orgA/farms/$_farmHt/tasks/$_taskHtId/revisions/1/attachments/$_photoId.png',
                'createdAt': '2026-04-19T12:00:00Z',
              },
              'download': {
                'method': 'GET',
                'url': 'http://127.0.0.1:4555/attachments/$_photoId',
                'expiresAt': '2026-04-19T12:05:00Z',
              },
            });
          }
          if (path.endsWith('/reports') && options.method == 'GET') {
            return _jsonBody(200, {
              'items': [
                {
                  'id': demoId('9801'),
                  'organizationId': _orgA,
                  'farmId': _farmHt,
                  'taskId': _taskHtId,
                  'authorUserId': employeeHt,
                  'comment': 'Preuve prête.',
                  'quantityNote': null,
                  'photos': [
                    {
                      'id': _photoId,
                      'fileName': 'preuve.png',
                      'mimeType': 'image/png',
                      'sizeBytes': fictitiousPngBytes.length,
                      'status': 'ready',
                      'storageKey': 'orgs/$_orgA/farms/$_farmHt/tasks/$_taskHtId/revisions/1/attachments/$_photoId.png',
                      'createdAt': '2026-04-19T12:00:00Z',
                    },
                  ],
                  'validationStatus': 'submitted',
                  'revision': 1,
                  'previousRevisions': const <Object>[],
                  'submittedAt': '2026-04-19T12:00:00Z',
                  'updatedAt': '2026-04-19T12:00:00Z',
                },
              ],
              'nextCursor': null,
            });
          }
          final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
          final data = local.get(path, query: options.uri.queryParameters);
          if (path.endsWith('/tasks') && data['items'] is List) {
            for (final item in (data['items'] as List).whereType<Map<String, dynamic>>()) {
              if (item['id'] == _taskHtId) item['status'] = 'submitted';
            }
          }
          return _jsonBody(200, data);
        });

      final binaryDio = Dio()
        ..httpClientAdapter = _MemoryReviewAdapter((_) {
          if (failNextBinaryWithDrop) {
            final controller = StreamController<Uint8List>()
              ..add(Uint8List.fromList([137, 80, 78, 71]))
              ..addError(const SocketException('Coupure après en-têtes'))
              ..close();
            return ResponseBody(controller.stream, 200);
          }
          return ResponseBody.fromBytes(
            fictitiousPngBytes,
            200,
            headers: {
              'content-type': ['image/png'],
              'content-length': ['${fictitiousPngBytes.length}'],
            },
          );
        });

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
              return ApiClient(apiDio, binaryDio: binaryDio);
            }),
            localLatencyProvider.overrideWithValue(Duration.zero),
            fixtureDataProvider.overrideWith((ref) async => testFixtures),
            localDatabaseProvider.overrideWithValue(db),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 4, 19, 12, 30)),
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

      // 1. Coupure réseau après en-têtes -> erreur propre et chargement nettoyé.
      failNextBinaryWithDrop = true;
      await tester.tap(find.byKey(Key('task-report-review-photo-view-$_photoId')));
      await tester.pumpAndSettle();
      expect(find.byKey(Key('task-report-review-photo-loading-$_photoId')), findsNothing);
      expect(find.byKey(Key('task-report-review-photo-error-$_photoId')), findsOneWidget);
      expect(find.text('Réessayer'), findsOneWidget);

      // 2. Réessai réussi -> image affichée, puis masquage évince le MemoryImage exact du cache Flutter.
      failNextBinaryWithDrop = false;
      await tester.tap(find.byKey(Key('task-report-review-photo-view-$_photoId')));
      await tester.pumpAndSettle();

      final imgFinder = find.byKey(Key('task-report-review-photo-image-$_photoId'));
      expect(imgFinder, findsOneWidget);
      final provider1 = tester.widget<Image>(imgFinder).image;
      expect(PaintingBinding.instance.imageCache.containsKey(provider1), isTrue);

      await tester.tap(find.byKey(Key('task-report-review-photo-hide-$_photoId')));
      await tester.pumpAndSettle();
      expect(imgFinder, findsNothing);
      expect(PaintingBinding.instance.imageCache.containsKey(provider1), isFalse);

      // 3. Réouverture puis fermeture du dialogue -> éviction immédiate du cache Flutter.
      await tester.tap(find.byKey(Key('task-report-review-photo-view-$_photoId')));
      await tester.pumpAndSettle();
      final provider2 = tester.widget<Image>(imgFinder).image;
      expect(PaintingBinding.instance.imageCache.containsKey(provider2), isTrue);

      await tester.tap(find.byKey(const Key('task-report-review-close')));
      await tester.pumpAndSettle();
      expect(PaintingBinding.instance.imageCache.containsKey(provider2), isFalse);
    },
  );
}
