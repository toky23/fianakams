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
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/data/task_report_sync_service.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/domain/task_report_draft.dart';
import 'package:fianakams/features/tasks/presentation/task_report_drafts_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';

// Intégration réelle contre le vrai serveur Node.js local de la PR 26 (`backend/src/local/server.ts`)
// et son stockage privé isolé sur disque. Données et images 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _farmCe = demoId('1002');
final _taskHtId = demoId('801');
final _taskCeId = demoId('802');

final _secondFictionalPngBytes = Uint8List.fromList(
  base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=='),
);

Directory _repoRoot() => Directory.current.parent.parent;

bool _hasLocalNodeBackend() => File('${_repoRoot().path}/node_modules/.bin/tsx').existsSync();

Future<int> _pickFreePort() async {
  final socket = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = socket.port;
  await socket.close();
  return port;
}

Future<(Process, Uri)> _startRealLocalBackendServer({int? fixedPort}) async {
  final port = fixedPort ?? await _pickFreePort();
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
  throw StateError('Le serveur local Node.js PR 26 n’a pas démarré à temps sur $baseUrl.');
}

Future<void> _stopServer(Process process) async {
  process.kill();
  await process.exitCode.timeout(
    const Duration(seconds: 5),
    onTimeout: () {
      process.kill(ProcessSignal.sigkill);
      return -1;
    },
  );
}

void main() {
  test(
    'intégration réelle contre le serveur Node.js local PR 26 + stockage privé isolé + SQLite sur disque : '
    'hors ligne -> interruption après photo 1 -> fermeture/réouverture -> reprise sans doublon -> relecture binaire',
    skip: _hasLocalNodeBackend()
        ? false
        : 'Dépendances Node (node_modules/.bin/tsx) absentes dans cet environnement CI Flutter isolé.',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final (serverProcess, apiBaseUrl) = await _startRealLocalBackendServer();
      addTearDown(() => _stopServer(serverProcess));

      final tempDir = Directory.systemTemp.createTempSync('fianakams_real_server_sync_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dbFile = File('${tempDir.path}/real_server_sync.sqlite');

      final task = TaskItem(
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

      final employeeApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: employeeHt});
      final managerApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: managerHtCe});
      final reportPath = '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHtId/reports';

      // 1. Session 1 : brouillon hors ligne avec 2 vraies images PNG fictives, mis en file.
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
        comment: 'Collecte prouvée contre le vrai serveur local PR 26.',
        quantityNote: '48 œufs',
        photos: [photo1, photo2],
        now: fixedNow,
      );
      await firstRepo.queueDraftForSync(task: task, userId: employeeHt, now: fixedNow);

      expect((await managerApi.getJson(reportPath))['items'], isEmpty);

      // 2. Première tentative interrompue juste avant photo 2.
      var interrupted = false;
      final partialSync = TaskReportSyncService(
        api: employeeApi,
        drafts: firstRepo,
        clock: () => fixedNow.add(const Duration(minutes: 1)),
        beforePhotoStep: (draft, photo, index) async {
          if (index == 1 && !interrupted) {
            interrupted = true;
            throw const NetworkFailure();
          }
        },
      );
      final partial = await partialSync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
      expect(partial.syncedCount, 0);
      expect(partial.retryLaterCount, 1);

      final midDraft = await firstRepo.getForTask(task: task, userId: employeeHt);
      expect(midDraft?.status, TaskReportLocalStatus.queued);
      expect(midDraft?.photos[0].status, PendingPhotoStatus.confirmed);
      expect(midDraft?.photos[1].status, PendingPhotoStatus.pendingUpload);

      // Côté vrai serveur Node.js : 1 rapport, photo 1 ready, photo 2 pending_upload.
      final midServer = await managerApi.getJson(reportPath);
      final midItems = (midServer['items'] as List).cast<Map<String, dynamic>>();
      expect(midItems, hasLength(1));
      final midPhotos = (midItems.single['photos'] as List).cast<Map<String, dynamic>>();
      expect(midPhotos[0]['status'], 'ready');
      expect(midPhotos[1]['status'], 'pending_upload');

      // 3. Fermeture complète de SQLite puis réouverture et reprise contre le même vrai serveur local.
      await firstDb.close();
      final reopenedDb = LocalDatabase(NativeDatabase(dbFile));
      addTearDown(reopenedDb.close);
      final reopenedRepo = TaskReportDraftsRepository(reopenedDb);

      final resumeSync = TaskReportSyncService(
        api: employeeApi,
        drafts: reopenedRepo,
        clock: () => fixedNow.add(const Duration(minutes: 3)),
      );
      final resumed = await resumeSync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
      expect(resumed.syncedCount, 1);
      expect(resumed.retryLaterCount, 0);
      expect(resumed.failedCount, 0);

      final doneDraft = await reopenedRepo.getForTask(task: task, userId: employeeHt);
      expect(doneDraft?.status, TaskReportLocalStatus.synced);
      expect(doneDraft?.allPhotosConfirmed, isTrue);

      // 4. Vérifie côté vrai serveur Node.js : 1 seul rapport, 2 photos ready, relecture binaire exacte.
      final finalServer = await managerApi.getJson(reportPath);
      final finalItems = (finalServer['items'] as List).cast<Map<String, dynamic>>();
      expect(finalItems, hasLength(1));
      final finalPhotos = (finalItems.single['photos'] as List).cast<Map<String, dynamic>>();
      expect(finalPhotos.map((p) => p['status']).toList(), ['ready', 'ready']);

      final downloadDio = Dio(BaseOptions(responseType: ResponseType.bytes));
      addTearDown(downloadDio.close);
      for (final (photoId, expectedBytes) in [(photo1.id, fictitiousPngBytes), (photo2.id, _secondFictionalPngBytes)]) {
        final grant = await managerApi.getJson('$reportPath/attachments/$photoId/download-url');
        final url = (grant['download'] as Map<String, dynamic>)['url'] as String;
        final downloaded = await downloadDio.get<List<int>>(url);
        expect(downloaded.statusCode, 200);
        expect(Uint8List.fromList(downloaded.data!), expectedBytes);
      }
    },
  );

  test(
    'démarrage à froid avec API éteinte puis rétablissement automatique (vrai serveur Node.js PR 26, '
    'fichier SQLite réel, ZÉRO override org/farm/apiClient, aucun clic, aucun envoi hors périmètre)',
    skip: _hasLocalNodeBackend()
        ? false
        : 'Dépendances Node (node_modules/.bin/tsx) absentes dans cet environnement CI Flutter isolé.',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      // 1. Port loopback libre sur lequel AUCUN serveur n'écoute encore (démarrage à froid hors ligne).
      final port = await _pickFreePort();
      final apiBaseUrl = Uri.parse('http://127.0.0.1:$port');

      final tempDir = Directory.systemTemp.createTempSync('fianakams_real_cold_start_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final dbFile = File('${tempDir.path}/real_cold_start.sqlite');

      final taskInScope = TaskItem(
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
      final taskOutOfScope = TaskItem(
        id: _taskCeId,
        organizationId: _orgA,
        farmId: _farmCe,
        activity: Activity.crops,
        title: 'Tâche hors périmètre ferme',
        assigneeUserId: employeeHt,
        localDate: '2026-11-02',
        priority: TaskPriority.normal,
        status: TaskStatus.todo,
      );

      // 2. Deux brouillons mis en file sur disque SQLite pendant que le backend est réellement arrêté :
      //    - un dans la ferme autorisée de employeeHt (_farmHt),
      //    - un hors périmètre (_farmCe) qui ne doit JAMAIS être envoyé après revalidation.
      final seedDb = LocalDatabase(NativeDatabase(dbFile));
      final seedRepo = TaskReportDraftsRepository(seedDb);
      final photo1 = seedRepo.createPendingPhoto(
        fileName: 'reconnexion-auto-1.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: fixedNow,
      );
      final photo2 = seedRepo.createPendingPhoto(
        fileName: 'reconnexion-auto-2.png',
        mimeType: 'image/png',
        bytes: _secondFictionalPngBytes,
        now: fixedNow.add(const Duration(seconds: 3)),
      );
      await seedRepo.saveDraft(
        task: taskInScope,
        userId: employeeHt,
        comment: 'Reprise automatique à froid après démarrage du serveur local.',
        quantityNote: '36 œufs',
        photos: [photo1, photo2],
        now: fixedNow,
      );
      await seedRepo.queueDraftForSync(task: taskInScope, userId: employeeHt, now: fixedNow);

      await seedRepo.saveDraft(
        task: taskOutOfScope,
        userId: employeeHt,
        comment: 'Brouillon hors périmètre qui ne doit jamais partir.',
        photos: const [],
        now: fixedNow,
      );
      await seedRepo.queueDraftForSync(task: taskOutOfScope, userId: employeeHt, now: fixedNow);
      await seedDb.close();

      // 3. Démarrage à froid de l'app (ProviderContainer en mode localApi) sur le fichier SQLite réel,
      //    avec ZÉRO override de myOrganizationsProvider, currentOrganizationProvider, myFarmsProvider,
      //    farmScopeProvider ou apiClientProvider, et AUCUN interrupteur réseau.
      final appDb = LocalDatabase(NativeDatabase(dbFile));
      addTearDown(appDb.close);

      final localApiConfig = AppConfig.resolve(
        rawMode: 'local-api',
        rawApiBaseUrl: apiBaseUrl.toString(),
        isRelease: false,
      );

      final container = ProviderContainer(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(localApiConfig),
          localDatabaseProvider.overrideWithValue(appDb),
          clockProvider.overrideWithValue(() => fixedNow),
          taskReportSyncProbeConfigProvider.overrideWithValue(
            const TaskReportSyncProbeConfig(
              initialDelay: Duration(milliseconds: 120),
              maxDelay: Duration(milliseconds: 250),
              maxAttempts: 60,
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      container.read(demoUserProvider.notifier).select(employeeHt);

      // Active le contrôleur exactement comme `_LocalApiReportSyncLifecycle` au démarrage à froid de FianakamsApp.
      final sub = container.listen(taskReportSyncControllerProvider, (_, _) {}, fireImmediately: true);
      addTearDown(sub.close);

      // Vérifie que org/farmScope échouent bien par réseau au démarrage à froid et que la sonde démarre seule.
      final offlineDeadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(offlineDeadline)) {
        final uiState = container.read(taskReportSyncControllerProvider);
        if (!uiState.backendReachable && uiState.probeActive) break;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(container.read(currentOrganizationProvider).hasError, isTrue);
      expect(container.read(taskReportSyncControllerProvider).backendReachable, isFalse);
      expect(container.read(taskReportSyncControllerProvider).probeActive, isTrue);

      final stillQueued = await appDb.findTaskReportDraftRow(
        organizationId: _orgA,
        userId: employeeHt,
        farmId: _farmHt,
        taskId: _taskHtId,
      );
      expect(stillQueued?.syncStatus, 'queued');

      // 4. Rétablissement réel : démarrage du vrai serveur local Node.js PR 26 sur ce même port.
      //    AUCUN clic, AUCUN appel à syncPendingNow(), AUCUNE intervention sur l'état réseau !
      final (serverProcess, startedUrl) = await _startRealLocalBackendServer(fixedPort: port);
      addTearDown(() => _stopServer(serverProcess));
      expect(startedUrl, apiBaseUrl);

      // 5. Attend que la sonde automatique détecte /v1/health == 200, revalide org + farmScope auprès
      //    du vrai serveur, puis synchronise le brouillon dans le périmètre autorisé.
      final syncedDeadline = DateTime.now().add(const Duration(seconds: 15));
      TaskReportDraftRow? syncedRow;
      while (DateTime.now().isBefore(syncedDeadline)) {
        syncedRow = await appDb.findTaskReportDraftRow(
          organizationId: _orgA,
          userId: employeeHt,
          farmId: _farmHt,
          taskId: _taskHtId,
        );
        if (syncedRow?.syncStatus == 'synced') break;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(syncedRow?.syncStatus, 'synced');
      expect(container.read(currentOrganizationProvider).value?.organization.id, _orgA);
      expect(container.read(farmScopeProvider).value?.farms.map((f) => f.farm.id).toSet(), {_farmHt});
      expect(container.read(taskReportSyncControllerProvider).backendReachable, isTrue);
      expect(container.read(taskReportSyncControllerProvider).probeActive, isFalse);

      // Le brouillon hors périmètre (_farmCe) n'a JAMAIS été envoyé ni modifié.
      final untouchedOutOfScope = await appDb.findTaskReportDraftRow(
        organizationId: _orgA,
        userId: employeeHt,
        farmId: _farmCe,
        taskId: _taskCeId,
      );
      expect(untouchedOutOfScope?.syncStatus, 'queued');
      expect(untouchedOutOfScope?.serverReportId, isNull);

      // 6. Vérification côté vrai serveur local Node.js : 1 seul rapport, 2 photos ready, octets identiques.
      final managerApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: managerHtCe});
      final reportPath = '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHtId/reports';
      final serverList = await managerApi.getJson(reportPath);
      final items = (serverList['items'] as List).cast<Map<String, dynamic>>();
      expect(items, hasLength(1));
      final photos = (items.single['photos'] as List).cast<Map<String, dynamic>>();
      expect(photos.map((p) => p['status']).toList(), ['ready', 'ready']);

      final downloadDio = Dio(BaseOptions(responseType: ResponseType.bytes));
      addTearDown(downloadDio.close);
      for (final (photoId, expectedBytes) in [(photo1.id, fictitiousPngBytes), (photo2.id, _secondFictionalPngBytes)]) {
        final grant = await managerApi.getJson('$reportPath/attachments/$photoId/download-url');
        final url = (grant['download'] as Map<String, dynamic>)['url'] as String;
        final downloaded = await downloadDio.get<List<int>>(url);
        expect(downloaded.statusCode, 200);
        expect(Uint8List.fromList(downloaded.data!), expectedBytes);
      }
    },
  );
}
