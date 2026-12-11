import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/notifications/data/notifications_repository.dart';
import 'package:fianakams/features/notifications/domain/app_notification.dart';
import 'package:fianakams/features/notifications/presentation/notifications_providers.dart';
import 'package:fianakams/features/notifications/presentation/notifications_screen.dart';
import 'package:fianakams/features/tasks/data/task_issues_repository.dart';
import 'package:fianakams/features/tasks/domain/task_issue.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
  expect(finder, findsOneWidget);
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  testWidgets(
    'vrai serveur local Node.js : alerte interne unique aux responsables, sans détail privé, marquée lue et ouvre la tâche',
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

      final employeeClient = ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeHt});
      final empCeClient = ApiClient.create(baseUrl: origin, headers: {localUserHeader: employeeCe});
      final managerClient = ApiClient.create(baseUrl: origin, headers: {localUserHeader: managerHtCe});

      final employeeRepo = TaskIssuesRepository(employeeClient);
      final empHtNotifRepo = NotificationsRepository(ApiJsonSource(employeeClient), localApiClient: employeeClient);
      final empCeNotifRepo = NotificationsRepository(ApiJsonSource(empCeClient), localApiClient: empCeClient);
      final managerNotifRepo = NotificationsRepository(ApiJsonSource(managerClient), localApiClient: managerClient);

      const privateNote = 'Code cadenas privé 8899 — ne pas exposer';
      const idemKey = 'idem-notif-flow-001';

      // 1. L'employé de farmHt crée un signalement bloquant + rejeu idempotent.
      await tester.runAsync(() async {
        final first = await employeeRepo.createIssue(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          idempotencyKey: idemKey,
          description: privateNote,
          severity: TaskIssueSeverity.high,
          isBlocking: true,
        );
        final replay = await employeeRepo.createIssue(
          organizationId: _orgA,
          farmId: _farmHt,
          taskId: _taskHt1,
          idempotencyKey: idemKey,
          description: privateNote,
          severity: TaskIssueSeverity.high,
          isBlocking: true,
        );
        expect(replay.id, first.id);

        // L'employé de farmHt (non manager) ne voit aucune alerte task_issue.
        final empHtNotifs = await empHtNotifRepo.listNotifications(_orgA);
        expect(empHtNotifs.where((n) => n.isTaskIssueAlert), isEmpty);

        // L'employé d'une autre ferme (farmCe) ne voit ni badge ni alerte task_issue.
        final empCeNotifs = await empCeNotifRepo.listNotifications(_orgA);
        expect(empCeNotifs.where((n) => n.isTaskIssueAlert), isEmpty);

        // Le responsable de farmHt voit exactement 1 alerte non lue, sans détail privé.
        final mgrNotifs = await managerNotifRepo.listNotifications(_orgA);
        final alerts = mgrNotifs.where((n) => n.isTaskIssueAlert).toList();
        expect(alerts, hasLength(1));
        expect(alerts.first.read, isFalse);
        expect(alerts.first.taskId, _taskHt1);
        expect(alerts.first.title, isNot(contains('8899')));
        expect(alerts.first.title, isNot(contains(privateNote)));
      });

      // 2. Parcours UI réel : NotificationsScreen (manager) -> clic -> marquage lu -> TasksScreen ouvre la tâche.
      final db = LocalDatabase(NativeDatabase.memory());
      addTearDown(db.close);

      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final router = GoRouter(
        initialLocation: '/notifications',
        routes: [
          GoRoute(
            path: '/notifications',
            builder: (context, state) => const Scaffold(body: NotificationsScreen()),
          ),
          GoRoute(
            path: '/tasks',
            builder: (context, state) => const Scaffold(body: TasksScreen()),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(
              AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: origin.toString(), isRelease: false),
            ),
            localDatabaseProvider.overrideWithValue(db),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(tester.element(find.byType(NotificationsScreen)));
      container.read(demoUserProvider.notifier).select(managerHtCe);

      await _pumpUntilFound(tester, find.textContaining('Ouvrir la tâche'));
      expect(find.text('Souci bloquant signalé sur une tâche'), findsOneWidget);
      expect(find.textContaining('8899'), findsNothing);

      await tester.tap(find.text('Souci bloquant signalé sur une tâche'));
      await tester.pump();

      // Le dialogue de signalements de la tâche concernée s'ouvre automatiquement sur /tasks.
      await _pumpUntilFound(tester, find.textContaining(privateNote));

      // Vérifie que la notification est désormais marquée lue côté API locale.
      late final List<AppNotification> mgrNotifsAfter;
      await tester.runAsync(() async {
        mgrNotifsAfter = await managerNotifRepo.listNotifications(_orgA);
      });
      final alertsAfter = mgrNotifsAfter.where((n) => n.isTaskIssueAlert).toList();
      expect(alertsAfter, hasLength(1));
      expect(alertsAfter.first.read, isTrue);

      await tester.pump(const Duration(seconds: 4));
    },
  );

  testWidgets('changement de profil pendant await markAsRead annule la navigation et ne pose aucune cible', (
    tester,
  ) async {
    final completer = Completer<AppNotification?>();
    final alert = AppNotification(
      id: demoId('9910'),
      organizationId: _orgA,
      farmId: _farmHt,
      recipientUserId: managerHtCe,
      title: 'Souci bloquant signalé sur une tâche',
      createdAt: DateTime.utc(2026, 12, 11, 12),
      read: false,
      taskId: _taskHt1,
      kind: 'task_issue',
    );
    var navigatedToTasks = false;

    final router = GoRouter(
      initialLocation: '/notifications',
      routes: [
        GoRoute(
          path: '/notifications',
          builder: (context, state) => const Scaffold(body: NotificationsScreen()),
        ),
        GoRoute(
          path: '/tasks',
          builder: (context, state) {
            navigatedToTasks = true;
            return const Scaffold(body: Text('Tasks'));
          },
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(AppConfig.resolve(rawMode: 'local', rawApiBaseUrl: '', isRelease: false)),
          localDataSourceProvider.overrideWithValue(
            LocalDataSource(
              load: () async => testFixtures,
              latency: Duration.zero,
              simulation: const LocalSimulation(),
            ),
          ),
          notificationsRepositoryProvider.overrideWithValue(_DelayedMarkReadRepo([alert], completer)),
        ],
        child: MaterialApp.router(routerConfig: router),
      ),
    );
    await tester.pump();

    final container = ProviderScope.containerOf(tester.element(find.byType(NotificationsScreen)));
    container.read(demoUserProvider.notifier).select(managerHtCe);
    await _pumpUntilFound(tester, find.textContaining('Ouvrir la tâche'));

    await tester.tap(find.text('Souci bloquant signalé sur une tâche'));
    await tester.pump();

    // Changement de profil vers un employé non-manager avant la fin de markAsRead.
    container.read(demoUserProvider.notifier).select(employeeHt);
    await tester.pump();
    completer.complete(null);
    await tester.pumpAndSettle();

    expect(navigatedToTasks, isFalse);
    expect(container.read(pendingTaskIssueNavigationProvider), isNull);
  });
}

class _DelayedMarkReadRepo implements NotificationsRepository {
  _DelayedMarkReadRepo(this._items, this._completer);

  final List<AppNotification> _items;
  final Completer<AppNotification?> _completer;

  @override
  Future<List<AppNotification>> listNotifications(String organizationId) async => _items;

  @override
  Future<AppNotification?> markAsRead({required String organizationId, required String notificationId}) =>
      _completer.future;
}
