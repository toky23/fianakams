import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/local/local_backend.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/data/task_report_sync_service.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/domain/task_report_draft.dart';
import 'package:fianakams/features/tasks/presentation/task_report_drafts_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Toutes les données et images de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _taskHtId = demoId('801'); // « Ramasser les œufs », Ferme Hautes Terres, assignée à employeeHt

final _secondFictionalPngBytes = Uint8List.fromList(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='),
);

TaskItem _sampleTaskHt() => TaskItem(
  id: _taskHtId,
  organizationId: _orgA,
  farmId: _farmHt,
  activity: Activity.poultry,
  title: 'Ramasser les œufs',
  assigneeUserId: employeeHt,
  localDate: '2026-11-02',
  priority: TaskPriority.normal,
  status: TaskStatus.todo,
);

/// Serveur HTTP loopback autonome reproduisant le protocole API PR 25 + PR 26
/// (soumission idempotente, URL présignée PUT sur origin séparé sans auth, confirmation, lecture)
/// afin que la CI Flutter (sans `npm ci`) exécute toujours un vrai test réseau loopback.
class _LoopbackProtocolServers {
  _LoopbackProtocolServers._({required this.apiServer, required this.storageServer});

  final HttpServer apiServer;
  final HttpServer storageServer;
  final Map<String, Map<String, dynamic>> reportsByTask = {};
  final Map<String, String> idempotencyKeys = {};
  final Map<String, Uint8List> storedObjects = {};
  int submitCallCount = 0;
  int putCallCount = 0;
  int confirmCallCount = 0;

  Uri get apiBaseUrl => Uri.parse('http://127.0.0.1:${apiServer.port}');
  Uri get storageBaseUrl => Uri.parse('http://127.0.0.1:${storageServer.port}');

  static Future<_LoopbackProtocolServers> start() async {
    final apiServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final storageServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final harness = _LoopbackProtocolServers._(apiServer: apiServer, storageServer: storageServer);

    storageServer.listen((req) async {
      final key = req.uri.path.replaceFirst('/objects/', '');
      if (req.method == 'PUT') {
        harness.putCallCount += 1;
        // Vérifie qu'aucun en-tête d'auth applicative ne fuite vers le stockage présigné.
        if (req.headers.value('authorization') != null || req.headers.value(localUserHeader) != null) {
          req.response.statusCode = 400;
          await req.response.close();
          return;
        }
        final chunks = await req.toList();
        final bytes = Uint8List.fromList(chunks.expand((c) => c).toList());
        harness.storedObjects[key] = bytes;
        req.response.statusCode = 200;
        await req.response.close();
        return;
      }
      if (req.method == 'GET') {
        final bytes = harness.storedObjects[key];
        if (bytes == null) {
          req.response.statusCode = 404;
          await req.response.close();
          return;
        }
        req.response
          ..statusCode = 200
          ..headers.set('content-type', 'image/png')
          ..add(bytes);
        await req.response.close();
        return;
      }
      req.response.statusCode = 405;
      await req.response.close();
    });

    apiServer.listen((req) async {
      final path = req.uri.path;
      final userId = req.headers.value(localUserHeader);
      Future<void> sendJson(int status, Object body) async {
        req.response
          ..statusCode = status
          ..headers.set('content-type', 'application/json; charset=utf-8')
          ..write(jsonEncode(body));
        await req.response.close();
      }

      if (path == '/v1/health') {
        await sendJson(200, {'status': 'ok'});
        return;
      }
      if (userId == null) {
        await sendJson(401, {'code': 'UNAUTHENTICATED', 'message': 'Authentification requise.'});
        return;
      }

      final reportMatch = RegExp(r'^/v1/organizations/([^/]+)/farms/([^/]+)/tasks/([^/]+)/reports$').firstMatch(path);
      if (reportMatch != null && req.method == 'POST') {
        harness.submitCallCount += 1;
        final orgId = reportMatch.group(1)!;
        final farmId = reportMatch.group(2)!;
        final taskId = reportMatch.group(3)!;
        final idempKey = req.headers.value('idempotency-key');
        if (idempKey == null || idempKey.isEmpty) {
          await sendJson(400, {'code': 'VALIDATION_FAILED', 'message': 'Idempotency-Key requis.'});
          return;
        }
        final existing = harness.reportsByTask[taskId];
        if (existing != null) {
          if (harness.idempotencyKeys[taskId] == idempKey) {
            await sendJson(200, existing);
          } else {
            await sendJson(409, {'code': 'CONFLICT', 'message': 'Déjà soumis.'});
          }
          return;
        }
        final rawBody = await utf8.decoder.bind(req).join();
        final payload = jsonDecode(rawBody) as Map<String, dynamic>;
        final rawPhotos = (payload['photos'] as List? ?? const []).cast<Map<String, dynamic>>();
        final report = {
          'id': 'rep-$taskId',
          'organizationId': orgId,
          'farmId': farmId,
          'taskId': taskId,
          'authorUserId': userId,
          'comment': payload['comment'],
          'quantityNote': payload['quantityNote'],
          'photos': [
            for (final p in rawPhotos)
              {
                'id': p['id'],
                'storageKey': 'org/$orgId/farms/$farmId/tasks/$taskId/attachments/${p['id']}',
                'fileName': p['fileName'],
                'mimeType': p['mimeType'],
                'sizeBytes': p['sizeBytes'],
                'status': 'pending_upload',
              },
          ],
          'validationStatus': 'submitted',
          'submittedAt': fixedNow.toUtc().toIso8601String(),
        };
        harness.reportsByTask[taskId] = report;
        harness.idempotencyKeys[taskId] = idempKey;
        await sendJson(201, report);
        return;
      }

      if (reportMatch != null && req.method == 'GET') {
        final taskId = reportMatch.group(3)!;
        final existing = harness.reportsByTask[taskId];
        await sendJson(200, {
          'items': existing == null ? <Object>[] : [existing],
        });
        return;
      }

      final attachMatch = RegExp(
        r'^/v1/organizations/([^/]+)/farms/([^/]+)/tasks/([^/]+)/reports/attachments/([^/]+)/(upload-url|confirm|download-url)$',
      ).firstMatch(path);
      if (attachMatch != null) {
        final taskId = attachMatch.group(3)!;
        final photoId = attachMatch.group(4)!;
        final action = attachMatch.group(5)!;
        final report = harness.reportsByTask[taskId];
        if (report == null) {
          await sendJson(404, {'code': 'NOT_FOUND', 'message': 'Rapport introuvable.'});
          return;
        }
        final photos = (report['photos'] as List).cast<Map<String, dynamic>>();
        final photo = photos.where((p) => p['id'] == photoId).firstOrNull;
        if (photo == null) {
          await sendJson(404, {'code': 'NOT_FOUND', 'message': 'Photo introuvable.'});
          return;
        }
        final storageKey = photo['storageKey'] as String;

        if (action == 'upload-url' && req.method == 'POST') {
          if (photo['status'] == 'ready') {
            await sendJson(200, {'photo': photo, 'upload': null});
            return;
          }
          await sendJson(200, {
            'photo': photo,
            'upload': {
              'method': 'PUT',
              'url': '${harness.storageBaseUrl}/objects/$storageKey',
              'headers': {'content-type': photo['mimeType'], 'content-length': '${photo['sizeBytes']}'},
              'expiresAt': fixedNow.add(const Duration(minutes: 5)).toUtc().toIso8601String(),
            },
          });
          return;
        }

        if (action == 'confirm' && req.method == 'POST') {
          harness.confirmCallCount += 1;
          final stored = harness.storedObjects[storageKey];
          if (stored == null || stored.length != photo['sizeBytes']) {
            await sendJson(422, {'code': 'BUSINESS_RULE_VIOLATION', 'message': 'Fichier absent ou invalide.'});
            return;
          }
          photo['status'] = 'ready';
          await sendJson(200, photo);
          return;
        }

        if (action == 'download-url' && req.method == 'GET') {
          if (photo['status'] != 'ready') {
            await sendJson(409, {'code': 'CONFLICT', 'message': 'Photo non confirmée.'});
            return;
          }
          await sendJson(200, {
            'photo': photo,
            'download': {
              'method': 'GET',
              'url': '${harness.storageBaseUrl}/objects/$storageKey',
              'headers': const <String, String>{},
              'expiresAt': fixedNow.add(const Duration(minutes: 5)).toUtc().toIso8601String(),
            },
          });
          return;
        }
      }

      if (req.method == 'GET') {
        try {
          final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
          final data = local.get(path, query: req.uri.queryParameters);
          if (path.endsWith('/tasks') && data['items'] is List) {
            for (final item in (data['items'] as List).whereType<Map<String, dynamic>>()) {
              if (harness.reportsByTask.containsKey(item['id'])) {
                item['status'] = 'submitted';
              }
            }
          }
          await sendJson(200, data);
          return;
        } on AppFailure {
          await sendJson(404, {'code': 'NOT_FOUND', 'message': 'Introuvable.'});
          return;
        }
      }

      await sendJson(404, {'code': 'NOT_FOUND', 'message': 'Route inconnue: $path'});
    });

    return harness;
  }

  Future<void> close() async {
    await apiServer.close(force: true);
    await storageServer.close(force: true);
  }
}

void main() {
  HttpOverrides? previousOverrides;

  setUpAll(() async {
    await initializeDateFormatting('fr');
    previousOverrides = HttpOverrides.current;
    HttpOverrides.global = null;
  });

  tearDownAll(() {
    HttpOverrides.global = previousOverrides;
  });

  test('file hors ligne + interruption après photo 1 + fermeture/réouverture SQLite + reprise sans doublon '
      '(serveurs HTTP loopback, confirmation de toutes les photos requise avant synced)', () async {
    final servers = await _LoopbackProtocolServers.start();
    addTearDown(servers.close);

    final tempDir = Directory.systemTemp.createTempSync('fianakams_sync_loopback_');
    addTearDown(() => tempDir.deleteSync(recursive: true));
    final dbFile = File('${tempDir.path}/sync_loopback.sqlite');

    final task = _sampleTaskHt();
    final api = ApiClient.create(baseUrl: servers.apiBaseUrl, headers: {localUserHeader: employeeHt});

    // 1. Session 1 : saisie hors ligne (2 vraies photos PNG fictives) et mise en attente.
    final firstDb = LocalDatabase(NativeDatabase(dbFile));
    final firstRepo = TaskReportDraftsRepository(firstDb);

    final photo1 = firstRepo.createPendingPhoto(
      fileName: 'photo-fictive-1.png',
      mimeType: 'image/png',
      bytes: fictitiousPngBytes,
      now: fixedNow,
    );
    final photo2 = firstRepo.createPendingPhoto(
      fileName: 'photo-fictive-2.png',
      mimeType: 'image/png',
      bytes: _secondFictionalPngBytes,
      now: fixedNow.add(const Duration(seconds: 5)),
    );

    await firstRepo.saveDraft(
      task: task,
      userId: employeeHt,
      comment: 'Collecte réalisée hors connexion avec deux photos.',
      quantityNote: '48 œufs',
      photos: [photo1, photo2],
      now: fixedNow,
    );
    final queued = await firstRepo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);
    expect(queued.status, TaskReportLocalStatus.queued);
    expect(queued.idempotencyKey, isNotNull);

    // 2. Première synchronisation interrompue JUSTE AVANT photo 2.
    var interruptedOnce = false;
    final partialSync = TaskReportSyncService(
      api: api,
      drafts: firstRepo,
      clock: () => fixedNow.add(const Duration(minutes: 2)),
      beforePhotoStep: (draft, photo, index) async {
        if (index == 1 && !interruptedOnce) {
          interruptedOnce = true;
          throw const NetworkFailure();
        }
      },
    );
    final partial = await partialSync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
    expect(partial.syncedCount, 0);
    expect(partial.retryLaterCount, 1);

    // Tant que photo 2 n'est pas confirmée, le brouillon reste `queued` (jamais `synced`).
    final afterPartial = await firstRepo.getForTask(task: task, userId: employeeHt);
    expect(afterPartial?.status, TaskReportLocalStatus.queued);
    expect(afterPartial?.serverReportId, 'rep-$_taskHtId');
    expect(afterPartial?.photos[0].status, PendingPhotoStatus.confirmed);
    expect(afterPartial?.photos[1].status, PendingPhotoStatus.pendingUpload);

    // 3. Fermeture complète de la base SQLite puis réouverture et reprise sans doublon.
    await firstDb.close();
    final reopenedDb = LocalDatabase(NativeDatabase(dbFile));
    addTearDown(reopenedDb.close);
    final reopenedRepo = TaskReportDraftsRepository(reopenedDb);

    final resumeSync = TaskReportSyncService(
      api: api,
      drafts: reopenedRepo,
      clock: () => fixedNow.add(const Duration(minutes: 5)),
    );
    final resumed = await resumeSync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
    expect(resumed.syncedCount, 1);
    expect(resumed.retryLaterCount, 0);
    expect(resumed.failedCount, 0);

    // Aucun double envoi : 1 seule soumission POST .../reports, 2 PUT (1 par photo), 2 confirm (1 par photo).
    expect(servers.submitCallCount, 1);
    expect(servers.putCallCount, 2);
    expect(servers.confirmCallCount, 2);
    expect(servers.reportsByTask.length, 1);

    final completed = await reopenedRepo.getForTask(task: task, userId: employeeHt);
    expect(completed?.status, TaskReportLocalStatus.synced);
    expect(completed?.allPhotosConfirmed, isTrue);

    // Relecture binaire exacte des 2 photos.
    final downloadDio = Dio(BaseOptions(responseType: ResponseType.bytes));
    addTearDown(downloadDio.close);
    for (final (photoId, expectedBytes) in [(photo1.id, fictitiousPngBytes), (photo2.id, _secondFictionalPngBytes)]) {
      final grant = await api.getJson(
        '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHtId/reports/attachments/$photoId/download-url',
      );
      final url = (grant['download'] as Map<String, dynamic>)['url'] as String;
      final downloaded = await downloadDio.get<List<int>>(url);
      expect(Uint8List.fromList(downloaded.data!), expectedBytes);
    }
  });

  test('ne confirme jamais une photo sur upload == null seul sans statut explicite ready', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskReportDraftsRepository(db);
    final task = _sampleTaskHt();
    final photo = repo.createPendingPhoto(
      fileName: 'photo-non-prete.png',
      mimeType: 'image/png',
      bytes: fictitiousPngBytes,
      now: fixedNow,
    );
    await repo.saveDraft(
      task: task,
      userId: employeeHt,
      comment: 'Vérification du statut explicite ready.',
      photos: [photo],
      now: fixedNow,
    );
    await repo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);

    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
      ..httpClientAdapter = _MemoryProtocolAdapter((options) {
        ResponseBody jsonBody(int status, Object body) => ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
        if (options.uri.path.endsWith('/reports')) {
          return jsonBody(201, {'id': 'rep-ready-check'});
        }
        if (options.uri.path.endsWith('/upload-url')) {
          // Réponse anormale : upload null mais statut encore pending_upload.
          return jsonBody(200, {
            'photo': {'id': photo.id, 'status': 'pending_upload'},
            'upload': null,
          });
        }
        return jsonBody(404, {'code': 'NOT_FOUND', 'message': 'Inconnu'});
      });

    final sync = TaskReportSyncService(api: ApiClient(apiDio), drafts: repo, clock: () => fixedNow);
    final result = await sync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
    expect(result.syncedCount, 0);
    expect(result.retryLaterCount, 1);

    final reloaded = await repo.getForTask(task: task, userId: employeeHt);
    expect(reloaded?.status, TaskReportLocalStatus.queued);
    expect(reloaded?.photos.single.status, PendingPhotoStatus.pendingUpload);
    expect(reloaded?.allPhotosConfirmed, isFalse);
  });

  test('fige atomiquement le corps dès la première mise en file, même sans réponse serveur', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskReportDraftsRepository(db);
    final task = _sampleTaskHt();
    final photo = repo.createPendingPhoto(
      fileName: 'photo-figee.png',
      mimeType: 'image/png',
      bytes: fictitiousPngBytes,
      now: fixedNow,
    );
    final draft = await repo.saveDraft(
      task: task,
      userId: employeeHt,
      comment: 'Corps initial avant mise en file.',
      photos: [photo],
      now: fixedNow,
    );
    expect(draft.isEditable, isTrue);

    final queued = await repo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);
    expect(queued.status, TaskReportLocalStatus.queued);
    expect(queued.serverReportId, isNull);
    expect(queued.idempotencyKey, isNotNull);
    expect(queued.isEditable, isFalse);

    // Même avant toute réponse serveur (ex. perte de réponse réseau), aucune modification ni suppression n'est permise.
    await expectLater(
      repo.saveDraft(
        task: task,
        userId: employeeHt,
        comment: 'Tentative de modification après mise en file.',
        photos: [photo],
        now: fixedNow.add(const Duration(seconds: 10)),
      ),
      throwsA(isA<ConflictFailure>()),
    );
    await expectLater(repo.deleteDraft(task: task, userId: employeeHt), throwsA(isA<ConflictFailure>()));

    // Une remise en file conserve exactement la même clé d'idempotence et le même corps.
    final queuedAgain = await repo.queueDraftForSync(
      task: task,
      userId: employeeHt,
      now: fixedNow.add(const Duration(seconds: 20)),
    );
    expect(queuedAgain.idempotencyKey, queued.idempotencyKey);
    expect(queuedAgain.comment, 'Corps initial avant mise en file.');
  });

  test('revalide le périmètre après un appel asynchrone avant toute écriture SQLite', () async {
    final db = LocalDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    final repo = TaskReportDraftsRepository(db);
    final task = _sampleTaskHt();
    final photo = repo.createPendingPhoto(
      fileName: 'photo-scope.png',
      mimeType: 'image/png',
      bytes: fictitiousPngBytes,
      now: fixedNow,
    );
    await repo.saveDraft(
      task: task,
      userId: employeeHt,
      comment: 'Test changement de périmètre en cours de vol.',
      photos: [photo],
      now: fixedNow,
    );
    await repo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);

    var scopeActive = true;
    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
      ..httpClientAdapter = _MemoryProtocolAdapter((options) {
        // Simule un changement de compte/ferme pendant le vol du POST .../reports.
        scopeActive = false;
        return ResponseBody.fromString(
          jsonEncode({'id': 'rep-should-not-write'}),
          201,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );
      });

    final sync = TaskReportSyncService(api: ApiClient(apiDio), drafts: repo, clock: () => fixedNow);
    final result = await sync.syncScope(
      organizationId: _orgA,
      userId: employeeHt,
      farmIds: {_farmHt},
      isScopeStillActive: () => scopeActive,
    );
    expect(result.abortedByScopeChange, isTrue);
    expect(result.syncedCount, 0);

    // Aucune écriture de serverReportId ne doit avoir eu lieu après le changement de périmètre.
    final afterAbort = await repo.getForTask(task: task, userId: employeeHt);
    expect(afterAbort?.serverReportId, isNull);
  });

  testWidgets('UI mode localApi : sonde automatique /v1/health détecte le retour du backend sans interrupteur, '
      'séparation compte/ferme et désactivation stricte en modes local et remote', (tester) async {
    // Garde de mode : strictement désactivé en `local` et en `remote` (production AWS non branchée).
    final localContainer = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(const AppConfig.local())]);
    addTearDown(localContainer.dispose);
    expect(localContainer.read(canSyncTaskReportsProvider), isFalse);
    expect(localContainer.read(taskReportSyncServiceProvider), isNull);

    final remoteContainer = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.resolve(
            rawMode: 'remote',
            rawApiBaseUrl: 'https://api.exemple.org',
            isRelease: true,
            rawCognitoHost: 'connexion.exemple.org',
            rawCognitoClientId: 'client123',
          ),
        ),
      ],
    );
    addTearDown(remoteContainer.dispose);
    expect(remoteContainer.read(canSyncTaskReportsProvider), isFalse);
    expect(remoteContainer.read(taskCurrentUserIdProvider), isNull);
    expect(remoteContainer.read(taskReportSyncServiceProvider), isNull);

    // Mode `localApi` dans TasksScreen avec protocole API PR 25/26 et indisponibilité réelle de `/v1/health`.
    final reportsByTask = <String, Map<String, dynamic>>{};
    final storedObjects = <String, Uint8List>{};
    var backendAvailable = true;
    var healthCalls = 0;
    var submitCalls = 0;
    var putCalls = 0;
    var confirmCalls = 0;

    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
      ..httpClientAdapter = _MemoryProtocolAdapter((options) {
        final path = options.uri.path;
        final userId = options.headers[localUserHeader] as String? ?? employeeHt;
        ResponseBody jsonBody(int status, Object body) => ResponseBody.fromString(
          jsonEncode(body),
          status,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

        if (path == '/v1/health') {
          healthCalls += 1;
          if (!backendAvailable) {
            throw DioException.connectionError(requestOptions: options, reason: 'serveur local arrêté');
          }
          return jsonBody(200, {'status': 'ok'});
        }

        final reportMatch = RegExp(r'^/v1/organizations/([^/]+)/farms/([^/]+)/tasks/([^/]+)/reports$').firstMatch(path);
        if (reportMatch != null && options.method == 'POST') {
          submitCalls += 1;
          final orgId = reportMatch.group(1)!;
          final farmId = reportMatch.group(2)!;
          final taskId = reportMatch.group(3)!;
          final payload = options.data as Map<String, dynamic>;
          final rawPhotos = (payload['photos'] as List? ?? const []).cast<Map<String, dynamic>>();
          final report = {
            'id': 'rep-$taskId',
            'organizationId': orgId,
            'farmId': farmId,
            'taskId': taskId,
            'authorUserId': userId,
            'comment': payload['comment'],
            'quantityNote': payload['quantityNote'],
            'photos': [
              for (final p in rawPhotos)
                {
                  'id': p['id'],
                  'storageKey': 'org/$orgId/farms/$farmId/tasks/$taskId/attachments/${p['id']}',
                  'fileName': p['fileName'],
                  'mimeType': p['mimeType'],
                  'sizeBytes': p['sizeBytes'],
                  'status': 'pending_upload',
                },
            ],
            'validationStatus': 'submitted',
            'submittedAt': fixedNow.toUtc().toIso8601String(),
          };
          reportsByTask[taskId] = report;
          return jsonBody(201, report);
        }

        final attachMatch = RegExp(
          r'^/v1/organizations/([^/]+)/farms/([^/]+)/tasks/([^/]+)/reports/attachments/([^/]+)/(upload-url|confirm)$',
        ).firstMatch(path);
        if (attachMatch != null && options.method == 'POST') {
          final taskId = attachMatch.group(3)!;
          final photoId = attachMatch.group(4)!;
          final action = attachMatch.group(5)!;
          final report = reportsByTask[taskId]!;
          final photos = (report['photos'] as List).cast<Map<String, dynamic>>();
          final photo = photos.firstWhere((p) => p['id'] == photoId);
          final key = photo['storageKey'] as String;
          if (action == 'upload-url') {
            return jsonBody(200, {
              'photo': photo,
              'upload': {
                'method': 'PUT',
                'url': 'http://127.0.0.1:4000/objects/$key',
                'headers': {'content-type': photo['mimeType'], 'content-length': '${photo['sizeBytes']}'},
                'expiresAt': fixedNow.add(const Duration(minutes: 5)).toUtc().toIso8601String(),
              },
            });
          }
          confirmCalls += 1;
          expect(storedObjects[key]?.length, photo['sizeBytes']);
          photo['status'] = 'ready';
          return jsonBody(200, photo);
        }

        final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
        final data = local.get(path, query: options.uri.queryParameters);
        if (path.endsWith('/tasks') && data['items'] is List) {
          for (final item in (data['items'] as List).whereType<Map<String, dynamic>>()) {
            if (reportsByTask.containsKey(item['id'])) {
              item['status'] = 'submitted';
            }
          }
        }
        return jsonBody(200, data);
      });

    final binaryDio = Dio()
      ..httpClientAdapter = _MemoryProtocolAdapter((options) {
        putCalls += 1;
        final key = options.uri.path.replaceFirst('/objects/', '');
        storedObjects[key] = options.data as Uint8List;
        return ResponseBody.fromString('', 200);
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
          taskReportSyncProbeConfigProvider.overrideWithValue(
            const TaskReportSyncProbeConfig(
              initialDelay: Duration(milliseconds: 50),
              maxDelay: Duration(milliseconds: 100),
              maxAttempts: 10,
            ),
          ),
          apiClientProvider.overrideWith((ref) {
            apiDio.options.headers[localUserHeader] = ref.watch(demoUserProvider);
            return ApiClient(apiDio, binaryDio: binaryDio);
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
    container.read(demoUserProvider.notifier).select(employeeHt);
    await tester.pumpAndSettle();

    // Coupure du backend juste avant la mise en file.
    backendAvailable = false;

    final openButton = find.byKey(Key('task-report-open-$_taskHtId'));
    expect(openButton, findsOneWidget);
    await tester.ensureVisible(openButton);
    await tester.pumpAndSettle();
    await tester.tap(openButton);
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('task-report-comment-field')), 'Envoi différé hors ligne.');
    await tester.tap(find.byKey(const Key('task-report-add-photo')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('task-report-queue-sync')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.textContaining('En attente d’envoi'), findsOneWidget);
    expect(find.text('API indisponible — reprise auto (1)'), findsOneWidget);
    expect(submitCalls, 0);
    expect(healthCalls, greaterThanOrEqualTo(1));

    // Retour du backend -> la sonde `/v1/health` détecte seule la disponibilité et déclenche l'envoi,
    // sans aucun clic ni provider réseau forcé.
    backendAvailable = true;
    await tester.pump(const Duration(milliseconds: 120));
    await tester.pumpAndSettle();

    final syncedRow = await db.findTaskReportDraftRow(
      organizationId: _orgA,
      userId: employeeHt,
      farmId: _farmHt,
      taskId: _taskHtId,
    );
    expect(syncedRow?.syncStatus, 'synced');
    expect(submitCalls, 1);
    expect(putCalls, 1);
    expect(confirmCalls, 1);
    expect(find.byKey(const Key('tasks-report-sync-button')), findsNothing);

    // Cloisonnement strict compte/ferme : un autre compte ne voit pas le brouillon de employeeHt.
    container.read(demoUserProvider.notifier).select(employeeCe);
    await tester.pumpAndSettle();
    expect(find.byKey(Key('task-report-badge-$_taskHtId')), findsNothing);
  });

  test('local-api refuse un hôte d’API non loopback pour la synchronisation photo', () {
    for (final rawUrl in ['https://api.exemple.org', 'http://192.168.1.50:3000', 'https://127.0.0.1:3000']) {
      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: rawUrl, isRelease: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      expect(container.read(canSyncTaskReportsProvider), isFalse, reason: 'Doit refuser $rawUrl');
      expect(container.read(taskReportSyncServiceProvider), isNull, reason: 'Service nul pour $rawUrl');
    }
  });

  test(
    'budget de réessais et backoff : ne remet pas _probeAttempts à zéro si /v1/health est OK mais PUT échoue',
    () async {
      const probeConfig = TaskReportSyncProbeConfig(
        initialDelay: Duration(milliseconds: 25),
        maxDelay: Duration(milliseconds: 80),
        maxAttempts: 3,
      );
      expect(probeConfig.delayForAttempt(0), const Duration(milliseconds: 25));
      expect(probeConfig.delayForAttempt(1), const Duration(milliseconds: 50));
      expect(probeConfig.delayForAttempt(2), const Duration(milliseconds: 80));
      expect(probeConfig.delayForAttempt(3), const Duration(milliseconds: 80));

      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final repo = TaskReportDraftsRepository(db);
      final task = _sampleTaskHt();
      final photo = repo.createPendingPhoto(
        fileName: 'photo-backoff.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: fixedNow,
      );
      await repo.saveDraft(
        task: task,
        userId: employeeHt,
        comment: 'Test budget borné quand stockage privé échoue.',
        photos: [photo],
        now: fixedNow,
      );
      await repo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);

      var healthCalls = 0;
      var putAttempts = 0;
      final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'))
        ..httpClientAdapter = _MemoryProtocolAdapter((options) {
          final path = options.uri.path;
          final userId = options.headers[localUserHeader] as String? ?? employeeHt;
          ResponseBody jsonBody(int status, Object body) => ResponseBody.fromString(
            jsonEncode(body),
            status,
            headers: {
              Headers.contentTypeHeader: [Headers.jsonContentType],
            },
          );
          if (path == '/v1/health') {
            healthCalls += 1;
            return jsonBody(200, {'status': 'ok'});
          }
          if (path.endsWith('/reports') && options.method == 'POST') {
            return jsonBody(201, {'id': 'rep-backoff'});
          }
          if (path.endsWith('/upload-url') && options.method == 'POST') {
            return jsonBody(200, {
              'photo': {'id': photo.id, 'status': 'pending_upload'},
              'upload': {
                'method': 'PUT',
                'url': 'http://127.0.0.1:4100/objects/test',
                'headers': {'content-type': 'image/png', 'content-length': '${photo.bytes.length}'},
              },
            });
          }
          final local = LocalBackend(testFixtures, userId: userId, now: fixedNow);
          return jsonBody(200, local.get(path, query: options.uri.queryParameters));
        });

      final binaryDio = Dio()
        ..httpClientAdapter = _MemoryProtocolAdapter((options) {
          putAttempts += 1;
          // Le stockage privé échoue continuellement alors que /v1/health répond toujours 200 OK.
          throw DioException.connectionError(requestOptions: options, reason: 'stockage privé indisponible');
        });

      final container = ProviderContainer(
        overrides: [
          appConfigProvider.overrideWithValue(
            AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: 'http://127.0.0.1:3000', isRelease: false),
          ),
          taskReportSyncProbeConfigProvider.overrideWithValue(probeConfig),
          apiClientProvider.overrideWith((ref) {
            apiDio.options.headers[localUserHeader] = ref.watch(demoUserProvider);
            return ApiClient(apiDio, binaryDio: binaryDio);
          }),
          localDatabaseProvider.overrideWithValue(db),
          clockProvider.overrideWithValue(() => fixedNow),
        ],
      );
      addTearDown(container.dispose);

      container.read(demoUserProvider.notifier).select(employeeHt);
      await container.read(taskReportDraftsProvider.future);
      final sub = container.listen(taskReportSyncControllerProvider, (_, _) {}, fireImmediately: true);
      addTearDown(sub.close);

      // Attend l'épuisement exact du budget (1 tentative initiale + 3 réessais backoff = 4 tentatives PUT max).
      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (DateTime.now().isBefore(deadline)) {
        final uiState = container.read(taskReportSyncControllerProvider);
        if (!uiState.syncing && !uiState.probeActive && uiState.probeAttempts == 3) break;
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      final finalState = container.read(taskReportSyncControllerProvider);
      expect(finalState.probeActive, isFalse);
      expect(finalState.probeAttempts, 3);
      expect(putAttempts, 4); // 1 initiale + 3 réessais bornés
      expect(healthCalls, 4);

      // Vérifie qu'aucune boucle infinie ne continue après épuisement du budget.
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(putAttempts, 4);
      expect(healthCalls, 4);

      final stillQueued = await repo.getForTask(task: task, userId: employeeHt);
      expect(stillQueued?.status, TaskReportLocalStatus.queued);
    },
  );
}

class _MemoryProtocolAdapter implements HttpClientAdapter {
  _MemoryProtocolAdapter(this.respond);
  final ResponseBody Function(RequestOptions options) respond;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => respond(options);

  @override
  void close({bool force = false}) {}
}
