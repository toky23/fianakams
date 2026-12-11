import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:drift/native.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/crops/data/crops_repository.dart';
import 'package:fianakams/features/crops/domain/crop_cycle.dart';
import 'package:fianakams/features/crops/domain/plot.dart';
import 'package:fianakams/features/crops/presentation/crops_providers.dart';
import 'package:fianakams/features/crops/presentation/plot_cycles_dialog.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/operations/presentation/operations_screen.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

// Intégration réelle contre le vrai serveur local Node.js (`backend/src/local/server.ts`).
// Toutes les données de ce fichier sont 100 % fictives.

final _orgA = demoId('1');
final _farmHt = demoId('1001');
final _plotHtNord = demoId('501');
final _plotHtSud = demoId('502');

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
    'vrai serveur local Node.js : cycles culturaux par parcelle, rôles, concurrence, réessais et parcours UI',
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

      CropsRepository repoFor(String userId) {
        final client = ApiClient.create(baseUrl: origin, headers: {localUserHeader: userId});
        return CropsRepository(ApiJsonSource(client), localApiClient: client);
      }

      final managerRepo = repoFor(managerHtCe);
      final empHtRepo = repoFor(employeeHt);
      final empCeRepo = repoFor(employeeCe);
      final adminBRepo = repoFor(adminB);

      // 1. Contrôle des rôles, isolation et concurrence réelle sur le serveur HTTP local.
      late final CropCycle winningCycle;
      await tester.runAsync(() async {
        // Employé de la ferme lit l'historique mais ne peut pas ouvrir de cycle (403).
        final nordCycles = await empHtRepo.listPlotCycles(organizationId: _orgA, farmId: _farmHt, plotId: _plotHtNord);
        expect(nordCycles, hasLength(1));
        await expectLater(
          empHtRepo.openPlotCycle(
            organizationId: _orgA,
            farmId: _farmHt,
            plotId: _plotHtSud,
            idempotencyKey: 'emp-denied-1',
            species: 'Maïs',
            variety: '',
            plannedStartDate: '2026-11-10',
          ),
          throwsA(isA<PermissionFailure>()),
        );

        // Autre ferme / autre entreprise -> 404 (aucune fuite).
        await expectLater(
          empCeRepo.listPlotCycles(organizationId: _orgA, farmId: _farmHt, plotId: _plotHtNord),
          throwsA(isA<NotFoundFailure>()),
        );
        await expectLater(
          adminBRepo.listPlotCycles(organizationId: _orgA, farmId: _farmHt, plotId: _plotHtNord),
          throwsA(isA<NotFoundFailure>()),
        );

        // 4 requêtes simultanées sur Parcelle Sud avec clés distinctes -> 1 seule réussit, 3 conflits.
        var successes = 0;
        var conflicts = 0;
        CropCycle? created;
        await Future.wait(
          [1, 2, 3, 4].map((i) async {
            try {
              final c = await managerRepo.openPlotCycle(
                organizationId: _orgA,
                farmId: _farmHt,
                plotId: _plotHtSud,
                idempotencyKey: 'http-race-$i',
                species: 'Haricot',
                variety: 'Lot $i',
                plannedStartDate: '2026-11-10',
                actualStartDate: '2026-11-12',
              );
              successes++;
              created = c;
            } on ConflictFailure {
              conflicts++;
            }
          }),
        );
        expect(successes, 1);
        expect(conflicts, 3);
        winningCycle = created!;

        // Réessai idempotent avec la clé gagnante : même cycle retourné sans doublon.
        final winningIndex = int.parse(winningCycle.variety.split(' ').last);
        final replay = await managerRepo.openPlotCycle(
          organizationId: _orgA,
          farmId: _farmHt,
          plotId: _plotHtSud,
          idempotencyKey: 'http-race-$winningIndex',
          species: 'Haricot',
          variety: 'Lot $winningIndex',
          plannedStartDate: '2026-11-10',
          actualStartDate: '2026-11-12',
        );
        expect(replay.id, winningCycle.id);
      });

      // 2. Parcours UI : Manager clôture le cycle actif sur Parcelle Sud puis ouvre un nouveau cycle.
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
          child: const MaterialApp(home: OperationsScreen()),
        ),
      );
      await tester.pump();

      final container = ProviderScope.containerOf(tester.element(find.byType(OperationsScreen)));
      container.read(demoUserProvider.notifier).select(managerHtCe);
      await tester.pump();
      container.read(farmSelectionProvider.notifier).select(_farmHt);
      await tester.pump();

      // Aller sur l'onglet Parcelles puis ouvrir Parcelle Sud.
      await tester.tap(find.text('Parcelles'));
      await tester.pump(const Duration(milliseconds: 400));

      final sudPlotTile = find.byKey(Key('plot-item-$_plotHtSud'));
      await _pumpUntilFound(tester, sudPlotTile);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(sudPlotTile);

      // Clôture du cycle actif via le dialogue.
      final actualEndInput = find.byKey(const Key('cycle-actual-end-input'));
      await _pumpUntilFound(tester, actualEndInput);
      await tester.enterText(actualEndInput, '2027-01-20');
      await tester.tap(find.byKey(const Key('cycle-close-submit')));

      // Après clôture, le formulaire d'ouverture d'un nouveau cycle apparaît.
      final speciesInput = find.byKey(const Key('cycle-species-input'));
      await _pumpUntilFound(tester, speciesInput);
      await tester.enterText(speciesInput, 'Maïs');
      await tester.enterText(find.byKey(const Key('cycle-variety-input')), 'Jaune démo');
      await tester.enterText(find.byKey(const Key('cycle-planned-start-input')), '2027-02-01');
      await tester.enterText(find.byKey(const Key('cycle-planned-end-input')), '2027-06-01');
      await tester.tap(find.byKey(const Key('cycle-open-submit')));

      // L'historique contient désormais 2 cycles (Maïs actif + Haricot clôturé).
      await _pumpUntilFound(tester, find.text('Historique des cycles (2)'));
      expect(find.textContaining('Maïs · Jaune démo'), findsWidgets);
      expect(find.textContaining('Haricot'), findsOneWidget);

      await tester.tap(find.text('Fermer'));
      await tester.pumpAndSettle();

      // 3. Profil employé : lecture seule de l'historique, aucun formulaire d'édition.
      container.read(demoUserProvider.notifier).select(employeeHt);
      final scopeDeadline = DateTime.now().add(const Duration(seconds: 5));
      while (DateTime.now().isBefore(scopeDeadline)) {
        await tester.pump(const Duration(milliseconds: 50));
        final org = container.read(currentOrganizationProvider);
        final scope = container.read(farmScopeProvider);
        final plots = container.read(plotsProvider);
        if (!org.isLoading &&
            org.hasValue &&
            !scope.isLoading &&
            scope.hasValue &&
            scope.value!.farms.every((f) => !f.isManager) &&
            !plots.isLoading &&
            plots.hasValue) {
          break;
        }
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      }
      await tester.pump();
      await _pumpUntilFound(tester, sudPlotTile);
      await tester.tap(sudPlotTile);
      await _pumpUntilFound(tester, find.text('Historique des cycles (2)'));
      expect(find.byKey(const Key('cycle-open-submit')), findsNothing);
      expect(find.byKey(const Key('cycle-close-submit')), findsNothing);

      // Changement d'identité pendant que le dialogue est ouvert -> le dialogue se ferme immédiatement.
      container.read(demoUserProvider.notifier).select(managerHtCe);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Historique des cycles (2)'), findsNothing);

      // Laisse les requêtes HTTP de rechargement se terminer proprement pour purger les timers Dio.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
      await tester.pump(const Duration(seconds: 20));
    },
  );

  test('canViewCropCyclesProvider : autorisé en démo et API locale loopback, désactivé en mode connecté AWS', () {
    final localContainer = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(AppConfig.resolve(rawMode: 'local', rawApiBaseUrl: '', isRelease: false)),
      ],
    );
    expect(localContainer.read(canViewCropCyclesProvider), isTrue);
    expect(localContainer.read(canManageCropCyclesProvider), isFalse);
    localContainer.dispose();

    final localApiContainer = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: 'http://127.0.0.1:3000', isRelease: false),
        ),
      ],
    );
    expect(localApiContainer.read(canViewCropCyclesProvider), isTrue);
    expect(localApiContainer.read(canManageCropCyclesProvider), isTrue);
    localApiContainer.dispose();

    final cloudContainer = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(
          AppConfig.resolve(rawMode: 'remote', rawApiBaseUrl: 'https://api.example.invalid', isRelease: true),
        ),
      ],
    );
    expect(cloudContainer.read(canViewCropCyclesProvider), isFalse);
    expect(cloudContainer.read(canManageCropCyclesProvider), isFalse);
    cloudContainer.dispose();
  });

  testWidgets('réessai ambigu : même clé pour même payload, réconciliation avant nouvelle clé si modifié', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final fakeRepo = _AmbiguousRetryCropsRepo();
    final plot = Plot(
      id: _plotHtSud,
      farmId: _farmHt,
      landId: demoId('1101'),
      name: 'Parcelle Sud',
      surfaceHa: '6',
      isArchived: false,
      activeCycleId: null,
    );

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
          canManageCropCyclesProvider.overrideWithValue(true),
          cropsRepositoryProvider.overrideWithValue(fakeRepo),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showPlotCyclesDialog(
                  context,
                  organizationId: _orgA,
                  initialUserId: managerHtCe,
                  plot: plot,
                  isFarmManager: true,
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(tester.element(find.text('Ouvrir')));
    container.read(demoUserProvider.notifier).select(managerHtCe);
    await tester.pump();
    container.read(farmSelectionProvider.notifier).select(_farmHt);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Ouvrir'));
    await tester.pumpAndSettle();

    // 1. Première tentative qui échoue sur une erreur transitoire ambiguë.
    await tester.enterText(find.byKey(const Key('cycle-species-input')), 'Maïs');
    await tester.enterText(find.byKey(const Key('cycle-planned-start-input')), '2026-11-15');
    await tester.tap(find.byKey(const Key('cycle-open-submit')));
    await tester.pumpAndSettle();
    expect(fakeRepo.openKeys, hasLength(1));

    // 2. Réessai avec le MÊME payload -> réutilise exactement la même Idempotency-Key.
    await tester.tap(find.byKey(const Key('cycle-open-submit')));
    await tester.pumpAndSettle();
    expect(fakeRepo.openKeys, hasLength(2));
    expect(fakeRepo.openKeys[1], fakeRepo.openKeys[0]);

    // 3. Modification volontaire du payload après échec ambigu -> réconcilie (listCalls++) puis nouvelle clé.
    final listCallsBefore = fakeRepo.listCalls;
    fakeRepo.shouldFailOpen = false;
    await tester.enterText(find.byKey(const Key('cycle-species-input')), 'Haricot');
    await tester.tap(find.byKey(const Key('cycle-open-submit')));
    await tester.pumpAndSettle();
    expect(fakeRepo.listCalls, greaterThan(listCallsBefore));
    expect(fakeRepo.openKeys, hasLength(3));
    expect(fakeRepo.openKeys[2], isNot(fakeRepo.openKeys[0]));
  });
}

class _AmbiguousRetryCropsRepo implements CropsRepository {
  final List<String> openKeys = [];
  int listCalls = 0;
  bool shouldFailOpen = true;
  final List<CropCycle> _cycles = [];

  @override
  Future<List<Plot>> listPlots(String organizationId, String farmId) async => const [];

  @override
  Future<List<CropCycle>> listPlotCycles({
    required String organizationId,
    required String farmId,
    required String plotId,
  }) async {
    listCalls++;
    return List.of(_cycles);
  }

  @override
  Future<CropCycle> openPlotCycle({
    required String organizationId,
    required String farmId,
    required String plotId,
    required String idempotencyKey,
    required String species,
    required String variety,
    required String plannedStartDate,
    String? actualStartDate,
    String? plannedEndDate,
  }) async {
    openKeys.add(idempotencyKey);
    if (shouldFailOpen) {
      throw const NetworkFailure();
    }
    final created = CropCycle(
      id: demoId('6999'),
      organizationId: organizationId,
      farmId: farmId,
      plotId: plotId,
      species: species,
      variety: variety,
      plannedStartDate: plannedStartDate,
      actualStartDate: actualStartDate,
      plannedEndDate: plannedEndDate,
      actualEndDate: null,
      status: CropCycleStatus.active,
    );
    _cycles.add(created);
    return created;
  }

  @override
  Future<CropCycle> closePlotCycle({
    required String organizationId,
    required String farmId,
    required String plotId,
    required String cycleId,
    required String idempotencyKey,
    required String actualEndDate,
  }) async => throw UnimplementedError();
}
