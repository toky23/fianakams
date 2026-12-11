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
import 'package:fianakams/features/tasks/data/task_issues_repository.dart';
import 'package:fianakams/features/tasks/domain/task_issue.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Intégration réelle contre le vrai serveur local Node.js (`backend/src/local/server.ts`).
// Toutes les données de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _taskHt1 = demoId('801');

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
    'vrai serveur local Node.js : signalement bloquant par employé assigné, idempotence, permissions, badge tâche et traitement/résolution responsable',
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

      final employeeRepo = TaskIssuesRepository(
        ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeHt}),
      );
      final otherFarmRepo = TaskIssuesRepository(
        ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeCe}),
      );
      final otherOrgRepo = TaskIssuesRepository(ApiClient.create(baseUrl: origin, headers: {localUserHeader: adminB}));

      // 1. Vérification idempotence et permissions sur la vraie API locale.
      late final TaskIssue firstIssue;
      await tester.runAsync(() async {
        firstIssue = await employeeRepo.createIssue(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          idempotencyKey: 'local-server-idem-1',
          description: 'Pompe d’arrosage en panne.',
          severity: TaskIssueSeverity.high,
          isBlocking: true,
        );
        final replay = await employeeRepo.createIssue(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          idempotencyKey: 'local-server-idem-1',
          description: 'Pompe d’arrosage en panne.',
          severity: TaskIssueSeverity.high,
          isBlocking: true,
        );
        expect(replay.id, firstIssue.id);

        await expectLater(
          otherFarmRepo.listForTask(organizationId: _orgA, farmId: _farmHt, taskId: _taskHt1),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          otherOrgRepo.listForTask(organizationId: _orgA, farmId: _farmHt, taskId: _taskHt1),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          employeeRepo.updateStatus(
            organizationId: _orgA,
            farmId: _farmHt,
            taskId: _taskHt1,
            issueId: firstIssue.id,
            status: TaskIssueStatus.resolved,
          ),
          throwsA(isA<PermissionFailure>()),
        );
      });

      // 2. Parcours UI réel sur TasksScreen : badge « Souci bloquant » visible, puis traitement et résolution par le responsable.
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

      final blockingBadge = find.byKey(Key('task-blocking-issue-badge-$_taskHt1'));
      await _pumpUntilFound(tester, blockingBadge);
      expect(blockingBadge, findsOneWidget);

      final issuesBtn = find.byKey(Key('task-issues-open-$_taskHt1'));
      await tester.ensureVisible(issuesBtn);
      await tester.tap(issuesBtn);

      final inProgressBtn = find.byKey(Key('task-issue-in-progress-${firstIssue.id}'));
      await _pumpUntilFound(tester, inProgressBtn);
      await tester.tap(inProgressBtn);

      final resolveBtn = find.byKey(Key('task-issue-resolve-${firstIssue.id}'));
      await _pumpUntilGone(tester, inProgressBtn);
      expect(resolveBtn, findsOneWidget);
      await tester.tap(resolveBtn);

      await _pumpUntilGone(tester, resolveBtn);
      await tester.tap(find.byKey(const Key('task-issues-close')));
      await _pumpUntilGone(tester, find.byKey(const Key('task-issues-dialog')));

      // Après résolution, le badge bloquant disparaît sur TasksScreen.
      await _pumpUntilGone(tester, blockingBadge);
      expect(blockingBadge, findsNothing);

      // Changement de profil pendant que le dialogue est ouvert -> fermeture immédiate sans conserver les détails privés.
      await tester.ensureVisible(issuesBtn);
      await tester.tap(issuesBtn);
      await _pumpUntilFound(tester, find.byKey(Key('task-issue-card-${firstIssue.id}')));

      container.read(demoUserProvider.notifier).select(employeeCe);
      await _pumpUntilGone(tester, find.byKey(const Key('task-issues-dialog')));
      expect(find.byKey(const Key('task-issues-dialog')), findsNothing);
      expect(find.byKey(Key('task-issue-card-${firstIssue.id}')), findsNothing);

      // Laisse la dernière requête de changement de profil se terminer et les timers idle keep-alive expirer.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 250)));
      await tester.pump(const Duration(seconds: 15));
    },
  );
}
