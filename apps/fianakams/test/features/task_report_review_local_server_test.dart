import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_review_repository.dart';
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
          body: {'comment': 'Tentative de contournement.', 'photos': const <Object>[]},
        ),
        throwsA(isA<ConflictFailure>()),
      );
    },
  );
}
