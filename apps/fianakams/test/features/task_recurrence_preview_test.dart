import 'dart:async';

import 'package:drift/native.dart';
import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

class _RemoteStubSource implements JsonSource {
  final List<String> requestedPaths = [];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async {
    requestedPaths.add(path);
    if (path == '/v1/me/organizations') {
      return {
        'items': [
          {
            'organization': {
              'id': orgA,
              'name': 'Entreprise distante fictive',
              'currencyCode': 'MGA',
              'currencyDecimals': 0,
              'timezone': 'Indian/Antananarivo',
              'isFictitious': true,
            },
            'roles': ['admin'],
            'permissions': ['farms.all', 'farms.consolidated'],
          },
        ],
      };
    }
    if (path == '/v1/organizations/$orgA/farms') {
      return {
        'items': [
          {
            'farm': {
              'id': farmHt,
              'organizationId': orgA,
              'name': 'Hautes Terres',
              'timezone': 'Indian/Antananarivo',
              'activities': ['crops'],
              'status': 'active',
            },
            'access': {
              'roles': ['manager'],
              'financeAccess': 'manage',
              'viaOrganization': true,
            },
          },
        ],
        'canConsolidate': true,
      };
    }
    if (path == '/v1/organizations/$orgA/farms/$farmHt/tasks') {
      return {'items': <Map<String, dynamic>>[]};
    }
    throw StateError('Chemin inattendu en mode remote : $path');
  }

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) async =>
      ((await get(path, query: query))['items'] as List).cast<Map<String, dynamic>>();
}

/// Source locale qui met en attente la première requête `recurrence-preview` sur [pendingPreview]
/// afin de tester un changement de profil ou de ferme pendant un chargement en cours.
class _DelayedPreviewJsonSource implements JsonSource {
  _DelayedPreviewJsonSource(this._delegate, this.pendingPreview);

  final JsonSource _delegate;
  final Completer<Map<String, dynamic>> pendingPreview;
  int previewCalls = 0;

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) {
    if (path.endsWith('/tasks/recurrence-preview')) {
      previewCalls++;
      return pendingPreview.future;
    }
    return _delegate.get(path, query: query);
  }

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) =>
      _delegate.getAll(path, query: query);
}

Override _inMemoryDatabaseOverride() => localDatabaseProvider.overrideWith((ref) {
  final database = LocalDatabase(NativeDatabase.memory());
  ref.onDispose(database.close);
  return database;
});

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('LocalBackend : aperçu récurrence mensuelle ancrée au 31', () {
    test('année commune (2026) : 28 février puis retour au 31 mars, sans créer de tâche', () {
      final backend = backendFor(adminA);
      final beforeTasks = items(backend.get('/v1/organizations/$orgA/farms/$farmHt/tasks')).length;

      final response = backend.get(
        '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
        query: {'year': '2026', 'anchorDay': '31'},
      );
      final occurrences = (response['occurrences'] as List).cast<Map<String, dynamic>>();

      expect(response['year'], 2026);
      expect(response['isLeapYear'], isFalse);
      expect(response['anchorDay'], 31);
      expect(occurrences.map((o) => o['localDate']).toList(), ['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30']);
      expect(occurrences[1]['clamped'], isTrue);
      expect(occurrences[2]['clamped'], isFalse);

      final afterTasks = items(backend.get('/v1/organizations/$orgA/farms/$farmHt/tasks')).length;
      expect(afterTasks, beforeTasks);
    });

    test('année bissextile (2028) : 29 février puis retour au 31 mars', () {
      final backend = backendFor(managerHtCe);
      final response = backend.get(
        '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
        query: {'year': '2028', 'anchorDay': '31'},
      );
      final occurrences = (response['occurrences'] as List).cast<Map<String, dynamic>>();

      expect(response['year'], 2028);
      expect(response['isLeapYear'], isTrue);
      expect(occurrences.map((o) => o['localDate']).toList(), ['2028-01-31', '2028-02-29', '2028-03-31', '2028-04-30']);
      expect(occurrences[1]['clamped'], isTrue);
      expect(occurrences[2]['clamped'], isFalse);
    });

    test('jour mensuel 15 : dates intactes sans recalage', () {
      final backend = backendFor(adminA);
      final response = backend.get(
        '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
        query: {'year': '2026', 'anchorDay': '15'},
      );
      final occurrences = (response['occurrences'] as List).cast<Map<String, dynamic>>();

      expect(response['anchorDay'], 15);
      expect(occurrences.map((o) => o['localDate']).toList(), ['2026-01-15', '2026-02-15', '2026-03-15', '2026-04-15']);
      expect(occurrences.every((o) => o['clamped'] == false), isTrue);
    });

    test('jour mensuel 30 : 28/29 février puis retour au 30 mars', () {
      final backend = backendFor(managerHtCe);
      final common = backend.get(
        '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
        query: {'year': '2026', 'anchorDay': '30'},
      );
      final commonOccurrences = (common['occurrences'] as List).cast<Map<String, dynamic>>();
      expect(commonOccurrences.map((o) => o['localDate']).toList(), [
        '2026-01-30',
        '2026-02-28',
        '2026-03-30',
        '2026-04-30',
      ]);
      expect(commonOccurrences[1]['clamped'], isTrue);
      expect(commonOccurrences[2]['clamped'], isFalse);
      expect(commonOccurrences[3]['clamped'], isFalse);

      final leap = backend.get(
        '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
        query: {'year': '2028', 'anchorDay': '30'},
      );
      final leapOccurrences = (leap['occurrences'] as List).cast<Map<String, dynamic>>();
      expect(leapOccurrences.map((o) => o['localDate']).toList(), [
        '2028-01-30',
        '2028-02-29',
        '2028-03-30',
        '2028-04-30',
      ]);
      expect(leapOccurrences[1]['clamped'], isTrue);
      expect(leapOccurrences[2]['clamped'], isFalse);
    });

    test('profil non responsable : refus 403 (PermissionFailure)', () {
      expect(
        () => backendFor(employeeHt).get('/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview'),
        throwsA(isA<PermissionFailure>()),
      );
      expect(
        () => backendFor(memberA).get('/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview'),
        throwsA(isA<PermissionFailure>()),
      );
    });

    test('ferme hors entreprise : refus 404 uniforme (NotFoundFailure)', () {
      expect(
        () => backendFor(adminA).get('/v1/organizations/$orgA/farms/$farmB/tasks/recurrence-preview'),
        throwsA(isA<NotFoundFailure>()),
      );
    });
  });

  group('taskRecurrencePreviewProvider : verrouillage mode local et invalidation de cache', () {
    test('mode remote : invocation directe refusée avant tout accès au dépôt (0 appel réseau)', () async {
      final remoteSource = _RemoteStubSource();
      final remoteConfig = AppConfig.resolve(
        rawMode: 'remote',
        rawApiBaseUrl: 'https://api.exemple.org',
        isRelease: false,
      );
      final container = ProviderContainer(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(remoteConfig),
          jsonSourceProvider.overrideWithValue(remoteSource),
          clockProvider.overrideWithValue(() => fixedNow),
        ],
      );
      addTearDown(container.dispose);

      await expectLater(
        container.read(
          taskRecurrencePreviewProvider((organizationId: orgA, farmId: farmHt, year: 2026, anchorDay: 31)).future,
        ),
        throwsA(isA<NotAvailableFailure>()),
      );
      expect(remoteSource.requestedPaths, isEmpty);
    });

    test('changement de profil : le cache est invalidé, le profil restreint ne récupère pas l’ancien aperçu', () async {
      final container = ProviderContainer(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(const AppConfig.local()),
          localDataSourceProvider.overrideWithValue(
            LocalDataSource(
              load: () async => testFixtures,
              simulation: const LocalSimulation(),
              latency: Duration.zero,
            ),
          ),
          clockProvider.overrideWithValue(() => fixedNow),
        ],
      );
      addTearDown(container.dispose);

      final request = (organizationId: orgA, farmId: farmHt, year: 2026, anchorDay: 31);
      container.read(farmSelectionProvider.notifier).select(farmHt);
      final subscription = container.listen(taskRecurrencePreviewProvider(request), (_, _) {});
      addTearDown(subscription.close);

      final preview = await container.read(taskRecurrencePreviewProvider(request).future);
      expect(preview.occurrences.map((o) => o.localDate), contains('2026-02-28'));

      container.read(demoUserProvider.notifier).select(employeeHt);

      await expectLater(
        container.read(taskRecurrencePreviewProvider(request).future),
        throwsA(isA<PermissionFailure>()),
      );
    });
  });

  group('TasksScreen : aperçu récurrence mensuelle (point d’entrée réel)', () {
    Future<ProviderContainer> pumpLocalTasksScreen(
      WidgetTester tester, {
      required String userId,
      Size size = const Size(1280, 900),
      List<Override> extraOverrides = const [],
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            _inMemoryDatabaseOverride(),
            localDataSourceProvider.overrideWithValue(
              LocalDataSource(
                load: () async => testFixtures,
                simulation: const LocalSimulation(),
                latency: Duration.zero,
              ),
            ),
            clockProvider.overrideWithValue(() => fixedNow),
            ...extraOverrides,
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(userId);
      await tester.pumpAndSettle();
      return container;
    }

    for (final (label, size) in [('desktop', const Size(1280, 900)), ('mobile', const Size(390, 844))]) {
      testWidgets('profil autorisé ($label) : affiche 28 févr. 2026, 29 févr. 2028 et retour au 31 mars', (
        tester,
      ) async {
        await pumpLocalTasksScreen(tester, userId: adminA, size: size);

        final button = find.byKey(const Key('tasks-recurrence-preview-button'));
        expect(button, findsOneWidget);

        await tester.tap(button);
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsOneWidget);
        expect(find.byKey(const Key('task-recurrence-preview-notice')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-02-28')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-03-31')), findsOneWidget);
        expect(find.textContaining('Dernier jour de février (année commune)'), findsOneWidget);
        expect(find.textContaining('Retour au 31 mars'), findsOneWidget);

        await tester.tap(find.byKey(const Key('recurrence-year-2028')));
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('recurrence-occurrence-2028-02-29')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2028-03-31')), findsOneWidget);
        expect(find.textContaining('Dernier jour de février (année bissextile)'), findsOneWidget);

        await tester.tap(find.byKey(const Key('task-recurrence-preview-close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsNothing);
        expect(find.byKey(const Key('tasks-filter-overdue')), findsOneWidget);
      });

      testWidgets('profil autorisé ($label) : sélection du jour mensuel (15, 30, 31) et recalcul 2026/2028', (
        tester,
      ) async {
        await pumpLocalTasksScreen(tester, userId: adminA, size: size);

        await tester.tap(find.byKey(const Key('tasks-recurrence-preview-button')));
        await tester.pumpAndSettle();

        // Jour 31 par défaut.
        expect(find.byKey(const Key('recurrence-anchor-day-dropdown')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-02-28')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-03-31')), findsOneWidget);

        var currentDay = 31;
        Future<void> selectAnchorDay(int day) async {
          await tester.tap(find.byKey(const Key('recurrence-anchor-day-dropdown')));
          await tester.pumpAndSettle();
          final item = find.text('Jour $day');
          final delta = day < currentDay ? -200.0 : 200.0;
          await tester.scrollUntilVisible(item, delta, scrollable: find.byType(Scrollable).last);
          await tester.pumpAndSettle();
          await tester.tap(item.last);
          await tester.pumpAndSettle();
          currentDay = day;
        }

        // Jour 15 : intact tous les mois.
        await selectAnchorDay(15);
        expect(find.byKey(const Key('recurrence-occurrence-2026-01-15')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-02-15')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-03-15')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-04-15')), findsOneWidget);
        expect(find.textContaining('Dernier jour de février'), findsNothing);
        expect(find.text('Jour d’ancre (15)'), findsNWidgets(4));

        // Jour 30 : 28 février 2026 puis retour au 30 mars.
        await selectAnchorDay(30);
        expect(find.byKey(const Key('recurrence-occurrence-2026-02-28')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-03-30')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2026-04-30')), findsOneWidget);
        expect(find.textContaining('Dernier jour de février (année commune)'), findsOneWidget);
        expect(find.textContaining('Retour au 30 mars'), findsOneWidget);

        // Bascule 2028 : 29 février 2028 puis retour au 30 mars.
        await tester.tap(find.byKey(const Key('recurrence-year-2028')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('recurrence-occurrence-2028-02-29')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2028-03-30')), findsOneWidget);
        expect(find.textContaining('Dernier jour de février (année bissextile)'), findsOneWidget);

        // Retour au jour 31 sur 2028 : 29 février puis retour au 31 mars et 30 avril ramené.
        await selectAnchorDay(31);
        expect(find.byKey(const Key('recurrence-occurrence-2028-02-29')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2028-03-31')), findsOneWidget);
        expect(find.byKey(const Key('recurrence-occurrence-2028-04-30')), findsOneWidget);
        expect(find.textContaining('Retour au 31 mars'), findsOneWidget);
        expect(find.textContaining('Ramené au dernier jour du mois'), findsOneWidget);
      });
    }

    testWidgets(
      'changement de profil pendant un chargement en cours : ferme le dialogue et ignore l’ancienne réponse',
      (tester) async {
        final pendingPreview = Completer<Map<String, dynamic>>();
        final localSource = LocalDataSource(
          load: () async => testFixtures,
          simulation: const LocalSimulation(),
          latency: Duration.zero,
        );
        final delayedSource = _DelayedPreviewJsonSource(
          LocalJsonSource(source: localSource, userId: adminA, clock: () => fixedNow),
          pendingPreview,
        );

        final container = await pumpLocalTasksScreen(
          tester,
          userId: adminA,
          extraOverrides: [
            jsonSourceProvider.overrideWith((ref) {
              final activeUser = ref.watch(demoUserProvider);
              if (activeUser == adminA) return delayedSource;
              return LocalJsonSource(source: localSource, userId: activeUser, clock: () => fixedNow);
            }),
          ],
        );

        await tester.tap(find.byKey(const Key('tasks-recurrence-preview-button')));
        await tester.pump();
        await tester.pump();

        expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);
        expect(delayedSource.previewCalls, 1);

        // Changement de profil pendant que la requête d'aperçu est toujours en cours.
        container.read(demoUserProvider.notifier).select(employeeHt);
        await tester.pumpAndSettle();

        // Le dialogue s'est fermé et le bouton n'est plus proposé au profil restreint.
        expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsNothing);
        expect(find.byKey(const Key('tasks-recurrence-preview-button')), findsNothing);

        // Même si l'ancienne réponse arrive ensuite, rien ne s'affiche.
        pendingPreview.complete(
          backendFor(adminA).get(
            '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
            query: {'year': '2026', 'anchorDay': '31'},
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsNothing);
        expect(find.byKey(const Key('recurrence-occurrence-2026-02-28')), findsNothing);
      },
    );

    testWidgets('changement de ferme pendant un chargement en cours : ferme le dialogue et ignore l’ancienne réponse', (
      tester,
    ) async {
      final pendingPreview = Completer<Map<String, dynamic>>();
      final localSource = LocalDataSource(
        load: () async => testFixtures,
        simulation: const LocalSimulation(),
        latency: Duration.zero,
      );
      final delayedSource = _DelayedPreviewJsonSource(
        LocalJsonSource(source: localSource, userId: adminA, clock: () => fixedNow),
        pendingPreview,
      );

      final container = await pumpLocalTasksScreen(
        tester,
        userId: adminA,
        extraOverrides: [jsonSourceProvider.overrideWithValue(delayedSource)],
      );

      await tester.tap(find.byKey(const Key('tasks-recurrence-preview-button')));
      await tester.pump();
      await tester.pump();

      expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsOneWidget);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      // Changement de ferme pendant que l'aperçu est en cours de chargement.
      container.read(farmSelectionProvider.notifier).select(farmCe);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsNothing);

      pendingPreview.complete(
        backendFor(adminA).get(
          '/v1/organizations/$orgA/farms/$farmHt/tasks/recurrence-preview',
          query: {'year': '2026', 'anchorDay': '31'},
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-recurrence-preview-dialog')), findsNothing);
      expect(find.byKey(const Key('recurrence-occurrence-2026-02-28')), findsNothing);
    });

    testWidgets('non-régression autre profil (Employé Hautes Terres) : option absente', (tester) async {
      await pumpLocalTasksScreen(tester, userId: employeeHt);
      expect(find.byKey(const Key('tasks-recurrence-preview-button')), findsNothing);
    });

    testWidgets('non-régression autre profil (Membre familial) : option absente', (tester) async {
      await pumpLocalTasksScreen(tester, userId: memberA);
      expect(find.byKey(const Key('tasks-recurrence-preview-button')), findsNothing);
    });

    testWidgets('non-régression vue consolidée (Toutes les fermes) : option absente', (tester) async {
      final container = await pumpLocalTasksScreen(tester, userId: adminA);
      container.read(farmSelectionProvider.notifier).select(allFarmsSelection);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tasks-recurrence-preview-button')), findsNothing);
    });

    testWidgets('non-régression mode remote : option absente et aucun appel réseau recurrence-preview', (tester) async {
      tester.view.physicalSize = const Size(1280, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final remoteSource = _RemoteStubSource();
      final remoteConfig = AppConfig.resolve(
        rawMode: 'remote',
        rawApiBaseUrl: 'https://api.exemple.org',
        isRelease: false,
      );

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(remoteConfig),
            _inMemoryDatabaseOverride(),
            jsonSourceProvider.overrideWithValue(remoteSource),
            clockProvider.overrideWithValue(() => fixedNow),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('tasks-recurrence-preview-button')), findsNothing);
      expect(remoteSource.requestedPaths.any((p) => p.contains('recurrence-preview')), isFalse);
    });
  });
}
