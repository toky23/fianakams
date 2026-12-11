import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/data/task_report_review_repository.dart';
import 'package:fianakams/features/tasks/data/task_report_sync_service.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/domain/task_report_draft.dart';
import 'package:fianakams/features/tasks/domain/task_report_review.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';

// Intégration réelle contre le vrai serveur local Node.js (`backend/src/local/server.ts`).
// Toutes les données et photos de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _taskHt1 = demoId('801');
final _taskHt2 = demoId('802');
final _photoId = demoId('9711');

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
    'intégration réelle contre le vrai serveur local Node.js : droits, blocage photo en attente, '
    'validation atomique concurrente (200/409) et demande de correction motivée (task -> in_progress)',
    skip: _hasLocalNodeBackend()
        ? false
        : 'Dépendances Node (node_modules/.bin/tsx) absentes dans cet environnement CI Flutter isolé.',
    () async {
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      addTearDown(() => HttpOverrides.global = previousOverrides);

      final (serverProcess, apiBaseUrl) = await _startRealLocalBackendServer();
      addTearDown(() => _stopServer(serverProcess));

      final employeeApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: employeeHt});
      final managerApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: managerHtCe});
      final adminApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: adminA});
      final otherOrgApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: demoId('100')});

      final employeeReviewRepo = TaskReportReviewRepository(employeeApi);
      final managerReviewRepo = TaskReportReviewRepository(managerApi);
      final adminReviewRepo = TaskReportReviewRepository(adminApi);
      final otherOrgReviewRepo = TaskReportReviewRepository(otherOrgApi);

      // 1. L'employé soumet le rapport de _taskHt1 avec 1 photo PNG fictive (encore pending_upload).
      final reportPath1 = '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHt1/reports';
      await employeeApi.postJson(
        reportPath1,
        headers: {'Idempotency-Key': 'real-review-1'},
        body: {
          'comment': 'Collecte réalisée sur site.',
          'quantityNote': '48 œufs',
          'photos': [
            {
              'id': _photoId,
              'fileName': 'collecte-reelle-fictive.png',
              'mimeType': 'image/png',
              'sizeBytes': fictitiousPngBytes.length,
            },
          ],
        },
      );

      // 2. Aucun accès employé en écriture de décision (403 -> PermissionFailure).
      await expectLater(
        employeeReviewRepo.reviewReport(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          decision: TaskReportValidationStatus.validated,
        ),
        throwsA(isA<PermissionFailure>()),
      );

      // 3. Cloisonnement organisation/ferme (404 -> NotFoundFailure).
      await expectLater(
        otherOrgReviewRepo.reviewReport(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          decision: TaskReportValidationStatus.validated,
        ),
        throwsA(isA<NotFoundFailure>()),
      );

      // 4. Blocage tant que la photo est en attente (422 -> BusinessRuleFailure).
      await expectLater(
        managerReviewRepo.reviewReport(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          decision: TaskReportValidationStatus.validated,
        ),
        throwsA(isA<BusinessRuleFailure>()),
      );

      // 5. Transfert binaire + confirmation de la photo sur le vrai serveur privé isolé.
      final uploadGrant = await employeeApi.postJson('$reportPath1/attachments/$_photoId/upload-url');
      final upload = uploadGrant['upload'] as Map<String, dynamic>;
      final signedHeaders = {for (final e in (upload['headers'] as Map).entries) '${e.key}': '${e.value}'};
      await employeeApi.putBinary(
        Uri.parse(upload['url'] as String),
        bytes: fictitiousPngBytes,
        headers: signedHeaders,
      );
      await employeeApi.postJson('$reportPath1/attachments/$_photoId/confirm');

      // 6. Décisions concurrentes réelles entre managerHtCe et adminA : exactement 1 succès et 1 ConflictFailure.
      final outcomes = await Future.wait([
        managerReviewRepo
            .reviewReport(
              organizationId: _orgA,
              farmId: _farmHt,
              taskId: _taskHt1,
              decision: TaskReportValidationStatus.validated,
              reviewNote: 'Validé par responsable.',
            )
            .then<Object>((r) => r, onError: (Object e) => e),
        adminReviewRepo
            .reviewReport(
              organizationId: _orgA,
              farmId: _farmHt,
              taskId: _taskHt1,
              decision: TaskReportValidationStatus.validated,
              reviewNote: 'Validé par admin.',
            )
            .then<Object>((r) => r, onError: (Object e) => e),
      ]);
      final winners = outcomes.whereType<ServerTaskReport>().toList();
      final conflicts = outcomes.whereType<ConflictFailure>().toList();
      expect(winners, hasLength(1));
      expect(conflicts, hasLength(1));
      expect(winners.single.validationStatus, TaskReportValidationStatus.validated);
      expect(winners.single.reviewedByUserId, isNotNull);
      expect(winners.single.reviewedAt, isNotNull);

      // Vérifie que la tâche est bien passée à `done`.
      final tasks1 = await managerApi.getJson('/v1/organizations/$_orgA/farms/$_farmHt/tasks');
      final task1After = (tasks1['items'] as List).cast<Map<String, dynamic>>().firstWhere((t) => t['id'] == _taskHt1);
      expect(task1After['status'], 'done');

      // 7. Deuxième tâche : demande de correction motivée -> validationStatus=rejected et task.status=in_progress.
      final reportPath2 = '/v1/organizations/$_orgA/farms/$_farmHt/tasks/$_taskHt2/reports';
      await employeeApi.postJson(
        reportPath2,
        headers: {'Idempotency-Key': 'real-review-2'},
        body: {'comment': 'Désherbage partiel.', 'photos': const <Object>[]},
      );

      final rejected = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt2,
        decision: TaskReportValidationStatus.rejected,
        reviewNote: 'Terminer la rangée nord avant validation.',
      );
      expect(rejected.validationStatus, TaskReportValidationStatus.rejected);
      expect(rejected.reviewedByUserId, managerHtCe);
      expect(rejected.reviewedAt, isNotNull);
      expect(rejected.reviewNote, 'Terminer la rangée nord avant validation.');

      final tasks2 = await managerApi.getJson('/v1/organizations/$_orgA/farms/$_farmHt/tasks');
      final task2After = (tasks2['items'] as List).cast<Map<String, dynamic>>().firstWhere((t) => t['id'] == _taskHt2);
      expect(task2After['status'], 'in_progress');

      // 8. L'employé assigné peut lire le motif de retour dans son espace, sans qu'un autre employé y accède,
      //    et la règle « 1 rapport » reste strictement préservée (toute resoumission directe renvoie 409).
      final employeeReadBack = await employeeReviewRepo.getForTask(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt2,
      );
      expect(employeeReadBack?.validationStatus, TaskReportValidationStatus.rejected);
      expect(employeeReadBack?.reviewNote, 'Terminer la rangée nord avant validation.');

      final otherEmployeeApi = ApiClient.create(baseUrl: apiBaseUrl, headers: {localUserHeader: employeeCe});
      final otherEmployeeRepo = TaskReportReviewRepository(otherEmployeeApi);
      await expectLater(
        otherEmployeeRepo.getForTask(organizationId: _orgA, farmId: _farmHt, taskId: _taskHt2),
        throwsA(isA<NotFoundFailure>()),
      );

      await expectLater(
        employeeApi.postJson(
          reportPath2,
          headers: {'Idempotency-Key': 'real-review-2-resubmit-blocked'},
          body: {'comment': 'Tentative sans previousRevision.', 'photos': const <Object>[]},
        ),
        throwsA(isA<ConflictFailure>()),
      );

      // 9. Resoumission versionnée légitime (révision 2) avec photo PNG fictive + rejeu idempotent +
      //    confirmation + validation ciblée (révision obsolète 1 -> 409, révision 2 -> 200 & task=done).
      final photoRev2Id = demoId('9722');
      final rev2Body = {
        'comment': 'Rangée nord terminée et désherbée complètement.',
        'quantityNote': 'Rangée nord + sud',
        'previousRevision': 1,
        'photos': [
          {
            'id': photoRev2Id,
            'fileName': 'desherbage-rev2.png',
            'mimeType': 'image/png',
            'sizeBytes': fictitiousPngBytes.length,
          },
        ],
      };
      final rev2Created = await employeeApi.postJson(
        reportPath2,
        headers: {'Idempotency-Key': 'real-review-2-rev2'},
        body: rev2Body,
      );
      expect(rev2Created['revision'], 2);
      expect(rev2Created['validationStatus'], 'submitted');
      final rev2History = (rev2Created['previousRevisions'] as List).cast<Map<String, dynamic>>();
      expect(rev2History, hasLength(1));
      expect(rev2History.single['revision'], 1);
      expect(rev2History.single['reviewNote'], 'Terminer la rangée nord avant validation.');

      // Rejeu idempotent -> même révision 2 sans doublon.
      final rev2Replayed = await employeeApi.postJson(
        reportPath2,
        headers: {'Idempotency-Key': 'real-review-2-rev2'},
        body: rev2Body,
      );
      expect(rev2Replayed['id'], rev2Created['id']);
      expect(rev2Replayed['revision'], 2);

      // Transfert binaire + confirmation de la photo de la révision 2.
      final grant2 = await employeeApi.postJson('$reportPath2/attachments/$photoRev2Id/upload-url');
      final upload2 = grant2['upload'] as Map<String, dynamic>;
      final headers2 = (upload2['headers'] as Map).map((k, v) => MapEntry('$k', '$v'));
      await employeeApi.putBinary(Uri.parse(upload2['url'] as String), bytes: fictitiousPngBytes, headers: headers2);
      await employeeApi.postJson('$reportPath2/attachments/$photoRev2Id/confirm');

      // Décision ciblant une révision obsolète (expectedRevision: 1) -> 409 ConflictFailure.
      await expectLater(
        managerReviewRepo.reviewReport(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt2,
          decision: TaskReportValidationStatus.validated,
          reviewNote: 'Obsolète',
          expectedRevision: 1,
        ),
        throwsA(isA<ConflictFailure>()),
      );

      // Validation ciblée sur la révision 2 -> 200, historique immuable conservé et tâche -> done.
      final validatedRev2 = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt2,
        decision: TaskReportValidationStatus.validated,
        reviewNote: 'Rangée nord conforme.',
        expectedRevision: 2,
      );
      expect(validatedRev2.revision, 2);
      expect(validatedRev2.validationStatus, TaskReportValidationStatus.validated);
      expect(validatedRev2.previousRevisions, hasLength(1));
      expect(validatedRev2.previousRevisions.single.reviewNote, 'Terminer la rangée nord avant validation.');

      final tasks2Final = await managerApi.getJson('/v1/organizations/$_orgA/farms/$_farmHt/tasks');
      final task2Final = (tasks2Final['items'] as List).cast<Map<String, dynamic>>().firstWhere(
        (t) => t['id'] == _taskHt2,
      );
      expect(task2Final['status'], 'done');
    },
  );

  test(
    'intégration réelle : demande de correction pendant un transfert photo interrompu, réouverture et resoumission sans reprendre l’ancienne file ni écraser une resoumission en cours',
    skip: _hasLocalNodeBackend() ? false : 'Backend Node local non installé dans cet environnement.',
    () async {
      final (process, origin) = await _startRealLocalBackendServer();
      addTearDown(() async {
        process.kill(ProcessSignal.sigterm);
        await process.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => -1);
      });

      final employeeApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeHt});
      final managerApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: managerHtCe});
      final managerReviewRepo = TaskReportReviewRepository(managerApi);

      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final draftsRepo = TaskReportDraftsRepository(db);
      final now = DateTime.utc(2026, 11, 2, 10, 0);

      final taskInProgress = TaskItem(
        id: _taskHt1,
        organizationId: _orgA,
        farmId: _farmHt,
        activity: null,
        title: 'Ramasser les œufs',
        assigneeUserId: employeeHt,
        localDate: '2026-11-02',
        priority: TaskPriority.normal,
        status: TaskStatus.inProgress,
      );

      // 1. L'employé prépare rev 1 avec une photo locale et met le brouillon en file.
      final photoRev1 = draftsRepo.createPendingPhoto(
        fileName: 'photo-rev1-interrompue.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: now,
      );
      await draftsRepo.saveDraft(
        task: taskInProgress,
        userId: employeeHt,
        comment: 'Première saisie avec photo interrompue.',
        quantityNote: '30 œufs',
        photos: [photoRev1],
        now: now,
      );
      await draftsRepo.queueDraftForSync(task: taskInProgress, userId: employeeHt, now: now);

      // 2. La synchro crée rev 1 sur le vrai serveur local mais le transfert photo échoue (réseau coupé).
      final interruptedSync = TaskReportSyncService(
        api: employeeApi,
        drafts: draftsRepo,
        clock: () => now.add(const Duration(minutes: 1)),
        beforePhotoStep: (_, _, _) async => throw const NetworkFailure(),
      );
      final interruptedResult = await interruptedSync.syncScope(
        organizationId: _orgA,
        userId: employeeHt,
        farmIds: {_farmHt},
      );
      expect(interruptedResult.retryLaterCount, 1);

      final draftAfterInterrupt = await draftsRepo.getForTask(task: taskInProgress, userId: employeeHt);
      expect(draftAfterInterrupt?.serverReportId, isNotNull);
      expect(draftAfterInterrupt?.status, TaskReportLocalStatus.queued);

      // 3. Pendant ce temps, le responsable demande une correction motivée sur rev 1 (photo encore pending_upload).
      final rejected = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt1,
        decision: TaskReportValidationStatus.rejected,
        reviewNote: 'Photo manquante et quantité à recompter.',
        expectedRevision: 1,
      );
      expect(rejected.validationStatus, TaskReportValidationStatus.rejected);
      expect(rejected.revision, 1);

      // 4. Si l'ancienne file tente de tourner avant réouverture, elle échoue proprement (409) sans corrompre la tâche.
      final normalSync = TaskReportSyncService(
        api: employeeApi,
        drafts: draftsRepo,
        clock: () => now.add(const Duration(minutes: 2)),
      );
      final staleQueueResult = await normalSync.syncScope(
        organizationId: _orgA,
        userId: employeeHt,
        farmIds: {_farmHt},
      );
      expect(staleQueueResult.failedCount, 1);
      final failedOldDraft = await draftsRepo.getForTask(task: taskInProgress, userId: employeeHt);
      expect(failedOldDraft?.status, TaskReportLocalStatus.syncFailed);

      // 5. L'employé rouvre le brouillon sur la tâche retournée, joint une nouvelle photo (photoId distinct)
      //    et enregistre la correction (previousRevision: 1) sans reprendre l'ancienne file.
      final photoRev2 = draftsRepo.createPendingPhoto(
        fileName: 'photo-rev2-nette.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: now.add(const Duration(minutes: 3)),
      );
      expect(photoRev2.id, isNot(photoRev1.id));

      final correctionDraft = await draftsRepo.saveDraft(
        task: taskInProgress,
        userId: employeeHt,
        comment: 'Quantité recomptée et nouvelle photo nette.',
        quantityNote: '44 œufs',
        photos: [photoRev2],
        now: now.add(const Duration(minutes: 3)),
        previousRevision: 1,
      );
      expect(correctionDraft.status, TaskReportLocalStatus.localDraft);
      expect(correctionDraft.previousRevision, 1);
      expect(correctionDraft.serverReportId, isNull);
      expect(correctionDraft.idempotencyKey, isNull);

      // 6. Mise en file de la resoumission : aucune écriture ne peut écraser cette resoumission déjà en cours.
      final queuedCorrection = await draftsRepo.queueDraftForSync(
        task: taskInProgress,
        userId: employeeHt,
        now: now.add(const Duration(minutes: 4)),
      );
      expect(queuedCorrection.status, TaskReportLocalStatus.queued);
      expect(queuedCorrection.idempotencyKey, contains('-rev-2'));

      await expectLater(
        draftsRepo.saveDraft(
          task: taskInProgress,
          userId: employeeHt,
          comment: 'Tentative d’écrasement pendant resoumission en cours',
          photos: [photoRev2],
          now: now.add(const Duration(minutes: 5)),
          previousRevision: 1,
        ),
        throwsA(isA<ConflictFailure>()),
      );

      // 7. Synchronisation réelle de la révision 2 + transfert binaire photo 2 + validation ciblée rev 2.
      final rev2SyncResult = await normalSync.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
      expect(rev2SyncResult.syncedCount, 1);

      final serverRev2 = await managerReviewRepo.getForTask(organizationId: _orgA, farmId: _farmHt, taskId: _taskHt1);
      expect(serverRev2?.revision, 2);
      expect(serverRev2?.validationStatus, TaskReportValidationStatus.submitted);
      expect(serverRev2?.photos.single.id, photoRev2.id);
      expect(serverRev2?.photos.single.status, ServerTaskReportPhotoStatus.ready);
      expect(serverRev2?.previousRevisions, hasLength(1));
      expect(serverRev2?.previousRevisions.single.photos.single.id, photoRev1.id);
      expect(serverRev2?.previousRevisions.single.photos.single.status, ServerTaskReportPhotoStatus.pendingUpload);

      final validated = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt1,
        decision: TaskReportValidationStatus.validated,
        reviewNote: 'Révision 2 complète et confirmée.',
        expectedRevision: 2,
      );
      expect(validated.revision, 2);
      expect(validated.validationStatus, TaskReportValidationStatus.validated);
    },
  );

  test(
    'concurrence déterministe : remplacement pour correction pendant qu’un transfert réel v1 est bloqué en vol, puis déblocage sans corrompre la génération corrigée',
    skip: _hasLocalNodeBackend() ? false : 'Backend Node local non installé dans cet environnement.',
    () async {
      final (process, origin) = await _startRealLocalBackendServer();
      addTearDown(() async {
        process.kill(ProcessSignal.sigterm);
        await process.exitCode.timeout(const Duration(seconds: 5), onTimeout: () => -1);
      });

      final putInFlight = Completer<void>();
      final releaseStalePutResponse = Completer<void>();
      var interceptedStalePut = false;

      final employeeDio = Dio(
        BaseOptions(
          baseUrl: origin.toString(),
          headers: {localUserHeader: employeeHt},
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 10),
        ),
      );
      final binaryDio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 10),
          responseType: ResponseType.plain,
        ),
      );
      binaryDio.interceptors.add(
        InterceptorsWrapper(
          onResponse: (response, handler) async {
            if (!interceptedStalePut && response.requestOptions.method == 'PUT') {
              interceptedStalePut = true;
              putInFlight.complete();
              // Bloque de façon déterministe la réponse du vrai transfert binaire PUT de v1.
              await releaseStalePutResponse.future;
            }
            handler.next(response);
          },
        ),
      );

      final employeeApi = ApiClient(employeeDio, binaryDio: binaryDio);
      final managerApi = ApiClient.create(baseUrl: origin, headers: {localUserHeader: managerHtCe});
      final managerReviewRepo = TaskReportReviewRepository(managerApi);

      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);
      final draftsRepo = TaskReportDraftsRepository(db);
      final now = DateTime.utc(2026, 11, 2, 14, 0);

      final taskInProgress = TaskItem(
        id: _taskHt1,
        organizationId: _orgA,
        farmId: _farmHt,
        activity: null,
        title: 'Ramasser les œufs',
        assigneeUserId: employeeHt,
        localDate: '2026-11-02',
        priority: TaskPriority.normal,
        status: TaskStatus.inProgress,
      );

      // 1. L'employé enregistre et met en file la révision 1 avec 1 photo.
      final photoRev1 = draftsRepo.createPendingPhoto(
        fileName: 'photo-v1-en-vol.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: now,
      );
      final draftV1 = await draftsRepo.saveDraft(
        task: taskInProgress,
        userId: employeeHt,
        comment: 'Soumission v1 dont le PUT binaire va être bloqué en vol.',
        quantityNote: '25 œufs',
        photos: [photoRev1],
        now: now,
      );
      await draftsRepo.queueDraftForSync(task: taskInProgress, userId: employeeHt, now: now);

      // 2. Démarre la synchro réelle v1 et attend que son transfert binaire PUT soit en vol (réponse bloquée).
      final syncService = TaskReportSyncService(
        api: employeeApi,
        drafts: draftsRepo,
        clock: () => now.add(const Duration(minutes: 1)),
      );
      final staleSyncFuture = syncService.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
      await putInFlight.future.timeout(const Duration(seconds: 5));

      // 3. Pendant que l'envoi v1 est toujours actif/suspendu :
      //    a) le responsable demande une correction motivée sur v1 ;
      final rejected = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt1,
        decision: TaskReportValidationStatus.rejected,
        reviewNote: 'Recompter et joindre une nouvelle photo.',
        expectedRevision: 1,
      );
      expect(rejected.validationStatus, TaskReportValidationStatus.rejected);

      //    b) l'employé ouvre et sauvegarde sa correction (nouvelle génération, nouveau draftId, nouveau photoId).
      final photoRev2 = draftsRepo.createPendingPhoto(
        fileName: 'photo-v2-corrigee.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: now.add(const Duration(minutes: 2)),
      );
      expect(photoRev2.id, isNot(photoRev1.id));

      final draftV2 = await draftsRepo.saveDraft(
        task: taskInProgress,
        userId: employeeHt,
        comment: 'Correction v2 complète.',
        quantityNote: '48 œufs',
        photos: [photoRev2],
        now: now.add(const Duration(minutes: 2)),
        previousRevision: 1,
      );
      expect(draftV2.id, isNot(draftV1.id));
      expect(draftV2.status, TaskReportLocalStatus.localDraft);
      expect(draftV2.previousRevision, 1);

      // 4. Débloque la réponse de l'ancien transfert v1 et laisse l'ancien envoi se terminer.
      releaseStalePutResponse.complete();
      final staleResult = await staleSyncFuture.timeout(const Duration(seconds: 5));
      expect(staleResult.syncedCount, 0);
      expect(staleResult.failedCount, 0);
      expect(staleResult.retryLaterCount, 0);

      // 5. La génération corrigée v2 doit être 100 % intacte (aucun champ écrasé par l'ancien envoi).
      final afterStaleFinish = await draftsRepo.getForTask(task: taskInProgress, userId: employeeHt);
      expect(afterStaleFinish, isNotNull);
      expect(afterStaleFinish!.id, draftV2.id);
      expect(afterStaleFinish.status, TaskReportLocalStatus.localDraft);
      expect(afterStaleFinish.previousRevision, 1);
      expect(afterStaleFinish.serverReportId, isNull);
      expect(afterStaleFinish.idempotencyKey, isNull);
      expect(afterStaleFinish.lastSyncError, isNull);
      expect(afterStaleFinish.comment, 'Correction v2 complète.');
      expect(afterStaleFinish.photos, hasLength(1));
      expect(afterStaleFinish.photos.single.id, photoRev2.id);
      expect(afterStaleFinish.photos.single.status, PendingPhotoStatus.pendingUpload);

      // 6. La génération corrigée est immédiatement renvoyable et validable en révision 2.
      await draftsRepo.queueDraftForSync(
        task: taskInProgress,
        userId: employeeHt,
        now: now.add(const Duration(minutes: 3)),
      );
      final rev2Result = await syncService.syncScope(organizationId: _orgA, userId: employeeHt, farmIds: {_farmHt});
      expect(rev2Result.syncedCount, 1);

      final validated = await managerReviewRepo.reviewReport(
        organizationId: _orgA,
        farmId: _farmHt,
        taskId: _taskHt1,
        decision: TaskReportValidationStatus.validated,
        reviewNote: 'Révision 2 validée après concurrence.',
        expectedRevision: 2,
      );
      expect(validated.revision, 2);
      expect(validated.validationStatus, TaskReportValidationStatus.validated);
      expect(validated.photos.single.id, photoRev2.id);
      expect(validated.photos.single.status, ServerTaskReportPhotoStatus.ready);
      expect(validated.previousRevisions.single.photos.single.id, photoRev1.id);
    },
  );
}
