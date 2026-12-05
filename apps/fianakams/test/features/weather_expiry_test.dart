import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/weather/data/weather_repository.dart';
import 'package:fianakams/features/weather/domain/weather.dart';
import 'package:fianakams/features/weather/presentation/weather_panel.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// 12:00 UTC = 15:00 à Madagascar (UTC+3). Toutes les données sont fictives.
final _now = DateTime.utc(2026, 11, 2, 12);

String _iso(DateTime instant) => instant.toUtc().toIso8601String();

Map<String, dynamic> _slot(int hours) => {
  'validAt': _iso(_now.add(Duration(hours: hours))),
  'temperatureC': 20.0 + hours,
  'humidityPct': 60 + hours,
  'windKmh': 10 + hours,
  'precipitationMm': 0.5,
  'precipitationProbabilityPct': 30,
};

Map<String, dynamic> _suggestion() => {
  'id': 'suggestion-1',
  'activity': 'crops',
  'label': 'Vérifier l’arrosage fictif',
  'explanation': 'Explication fictive.',
  'window': {'startDate': '2026-11-02', 'endDate': '2026-11-03'},
  'relatedTaskIds': ['task-1'],
  'isExampleThreshold': true,
};

/// Rapport fictif récupéré à [fetched] et valable [ttl].
WeatherReport _report({
  Duration ttl = const Duration(hours: 1),
  DateTime? fetched,
  bool isDemo = false,
  bool withSuggestion = true,
}) {
  final fetchedAt = fetched ?? _now.subtract(const Duration(minutes: 20));
  return WeatherReport.fromJson({
    'farmId': 'farm-1',
    'landId': null,
    'availability': 'available',
    'location': {'latitude': '-18.9', 'longitude': '47.5', 'isExample': true, 'source': 'farm'},
    'message': null,
    'snapshot': {
      'provider': {'id': 'fake', 'name': 'Fournisseur fictif', 'attribution': null},
      'isDemo': isDemo,
      'latitude': '-18.9',
      'longitude': '47.5',
      'timezone': 'Indian/Antananarivo',
      'fetchedAt': _iso(fetchedAt),
      'issuedAt': null,
      'expiresAt': _iso(fetchedAt.add(ttl)),
      'units': {'temperature': '°C', 'precipitation': 'mm', 'wind': 'km/h', 'humidity': '%', 'probability': '%'},
      'observation': {
        'observedAt': _iso(_now.subtract(const Duration(minutes: 30))),
        'temperatureC': 24.5,
        'humidityPct': 68,
        'windKmh': 9,
        'precipitationMm': 0,
      },
      'hourly': [for (var h = 1; h <= 4; h++) _slot(h)],
      'daily': [
        {
          'date': '2026-11-02',
          'temperatureMinC': 18,
          'temperatureMaxC': 28,
          'precipitationMm': 2,
          'precipitationProbabilityPct': 40,
          'windMaxKmh': 25,
        },
      ],
    },
    'suggestions': withSuggestion ? [_suggestion()] : <Object?>[],
  });
}

WeatherReport _noSnapshotReport() => WeatherReport.fromJson({
  'farmId': 'farm-1',
  'landId': null,
  'availability': 'no_coordinates',
  'location': null,
  'message': null,
  'snapshot': null,
  'suggestions': <Object?>[],
});

const _farm = Farm(
  id: 'farm-1',
  organizationId: 'org-1',
  name: 'Ferme fictive',
  region: 'Région fictive',
  commune: 'Commune fictive',
  location: null,
  timezone: 'Indian/Antananarivo',
  activities: [],
  isFictitious: true,
);

/// Échéance du rapport fictif par défaut (récupéré 20 min avant [_now], valable 1 h).
final _expiry = _now.add(const Duration(minutes: 40));

/// Banc d'essai : horloge déterministe (jamais l'heure système) calée sur le temps simulé des minuteries, avec
/// un décalage [skew] pour simuler une veille de l'appareil (l'horloge saute sans que les minuteries s'exécutent).
class _Harness {
  _Harness(this.reports);

  /// Rapports servis dans l'ordre à chaque requête (le dernier est répété).
  final List<WeatherReport> reports;
  late WidgetTester _tester;
  late DateTime _origin;
  Duration skew = Duration.zero;
  int requests = 0;
  int clockReads = 0;

  /// Instant courant : [_now] + temps simulé écoulé + saut éventuel de veille.
  DateTime get current => _now.add(_tester.binding.clock.now().difference(_origin)).add(skew);

  Future<void> pump(WidgetTester tester, {Size size = const Size(400, 800)}) async {
    _tester = tester;
    _origin = tester.binding.clock.now();
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          clockProvider.overrideWithValue(() {
            clockReads++;
            return current;
          }),
          weatherProvider.overrideWith((ref, site) async {
            final index = requests < reports.length ? requests : reports.length - 1;
            requests++;
            return reports[index];
          }),
          farmLandsProvider.overrideWith((ref, farmId) async => const <Land>[]),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: MediaQuery(
              data: MediaQueryData(size: size),
              child: const SingleChildScrollView(
                child: WeatherPanel(
                  farms: [MyFarm(farm: _farm, roles: [], financeAccess: FinanceAccess.none, viaOrganization: false)],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  /// Avance le temps simulé (donc l'horloge et les minuteries) de [duration].
  Future<void> advance(WidgetTester tester, Duration duration) => tester.pump(duration);

  /// Avance le temps simulé jusqu'à l'instant exact [instant].
  Future<void> advanceTo(WidgetTester tester, DateTime instant) => tester.pump(instant.difference(current));
}

void _expectFresh() {
  expect(find.text('À jour'), findsOneWidget);
  expect(find.text('Périmée'), findsNothing);
  expect(find.textContaining('Prévision périmée'), findsNothing);
  expect(find.text('Prochaines heures · prévision'), findsOneWidget);
  expect(find.text('Suggestions à examiner'), findsOneWidget);
}

void _expectStale() {
  expect(find.text('Périmée'), findsOneWidget);
  expect(find.text('À jour'), findsNothing);
  expect(find.textContaining('Prévision périmée : à ne pas utiliser pour décider'), findsOneWidget);
  expect(find.textContaining('Prochaines heures'), findsNothing);
  expect(find.text('Suggestions à examiner'), findsNothing);
  expect(find.textContaining('Vérifier l’arrosage fictif'), findsNothing);
  // Historiques conservés, labels de source inchangés.
  expect(find.textContaining('Observation ·'), findsOneWidget);
  expect(find.text('Prévisions journalières'), findsOneWidget);
  expect(find.text('Source : Fournisseur fictif'), findsOneWidget);
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('WeatherPanel : péremption pendant que le panneau reste ouvert', () {
    testWidgets('avant l’échéance : à jour ; à l’échéance exacte : périmé, sans action ni nouvelle requête', (
      tester,
    ) async {
      final harness = _Harness([_report()]); // expire à 12:40Z, soit 40 min après _now
      await harness.pump(tester);
      _expectFresh();
      expect(harness.requests, 1);

      await harness.advanceTo(tester, _expiry.subtract(const Duration(milliseconds: 1)));
      _expectFresh();
      expect(harness.requests, 1);

      await harness.advanceTo(tester, _expiry);
      _expectStale();
      expect(harness.requests, 1, reason: 'aucun rechargement : le rapport en mémoire est réévalué');
      expect(tester.takeException(), isNull);
    });

    testWidgets('pas de minuterie en boucle : aucun recalcul entre le rendu et l’échéance', (tester) async {
      final harness = _Harness([_report(ttl: const Duration(hours: 3))]);
      await harness.pump(tester);
      final reads = harness.clockReads;
      for (var minute = 0; minute < 100; minute++) {
        await harness.advance(tester, const Duration(minutes: 1));
      }
      expect(harness.clockReads, reads, reason: 'la minuterie unique n’a pas réveillé le panneau avant l’échéance');
      expect(find.text('À jour'), findsOneWidget);
      await harness.advance(tester, const Duration(minutes: 80));
      _expectStale();
      final afterExpiry = harness.clockReads;
      await harness.advance(tester, const Duration(days: 3));
      expect(harness.clockReads, afterExpiry, reason: 'plus aucun réveil une fois périmé');
      expect(harness.requests, 1);
    });

    testWidgets('échéance très lointaine : réveil unique plafonné, recalcul sans boucle rapide', (tester) async {
      final harness = _Harness([_report(ttl: const Duration(days: 10))]);
      await harness.pump(tester);
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(days: 1)); // plafond d'une veille
      expect(harness.clockReads, greaterThan(reads));
      final afterFirstWake = harness.clockReads;
      await harness.advance(tester, const Duration(hours: 12));
      expect(harness.clockReads, afterFirstWake, reason: 'nouvelle veille longue, pas de rafale');
      expect(find.text('À jour'), findsOneWidget);
      await harness.advance(tester, const Duration(days: 9));
      _expectStale();
      expect(harness.requests, 1);
    });

    testWidgets('reprise après veille : recalcul au retour au premier plan, sans nouvelle requête', (tester) async {
      final harness = _Harness([_report()]);
      await harness.pump(tester);
      _expectFresh();

      // L'appareil dort : l'horloge saute de 5 h, la minuterie n'a pas eu le temps de se déclencher.
      harness.skew += const Duration(hours: 5);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      await tester.pump();
      _expectFresh();

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      _expectStale();
      expect(harness.requests, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reprise avant l’échéance : reste à jour et la minuterie est réarmée sur l’échéance restante', (
      tester,
    ) async {
      final harness = _Harness([_report()]);
      await harness.pump(tester);
      harness.skew += const Duration(minutes: 30);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      _expectFresh();
      await harness.advanceTo(tester, _expiry);
      _expectStale();
      expect(harness.requests, 1);
    });

    testWidgets('rapport remplacé : ancienne minuterie annulée, nouvelle échéance suivie', (tester) async {
      final harness = _Harness([
        _report(), // expire à 12:40Z
        _report(ttl: const Duration(hours: 3)), // expire à 14:40Z
      ]);
      await harness.pump(tester);
      expect(harness.requests, 1);

      await harness.advance(tester, const Duration(minutes: 20));
      await tester.tap(find.byTooltip('Actualiser la météo'));
      await tester.pumpAndSettle();
      expect(harness.requests, 2);
      _expectFresh();

      // L'ancienne échéance (12:40Z) passe : la minuterie annulée ne réveille plus rien, le nouveau reste à jour.
      final reads = harness.clockReads;
      await harness.advanceTo(tester, _expiry.add(const Duration(minutes: 5)));
      expect(harness.clockReads, reads);
      _expectFresh();
      expect(harness.requests, 2);

      // Nouvelle échéance (14:40Z).
      final newExpiry = _now.add(const Duration(hours: 2, minutes: 40));
      await harness.advanceTo(tester, newExpiry.subtract(const Duration(seconds: 1)));
      _expectFresh();
      await harness.advanceTo(tester, newExpiry);
      _expectStale();
      expect(harness.requests, 2);
    });

    testWidgets('nouveau rapport déjà périmé à l’arrivée : état périmé, aucun réveil', (tester) async {
      final harness = _Harness([_report(), _report(ttl: const Duration(minutes: 5))]);
      await harness.pump(tester);
      _expectFresh();
      await harness.advanceTo(tester, _expiry);
      _expectStale();
      await tester.tap(find.byTooltip('Actualiser la météo'));
      await tester.pumpAndSettle();
      _expectStale();
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(days: 2));
      expect(harness.clockReads, reads);
      expect(harness.requests, 2);
    });

    testWidgets('widget démonté : minuterie annulée, aucune lecture d’horloge ni erreur ensuite', (tester) async {
      final harness = _Harness([_report()]);
      await harness.pump(tester);
      _expectFresh();
      await tester.pumpWidget(const SizedBox.shrink());
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(hours: 2));
      expect(harness.clockReads, reads);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(harness.clockReads, reads, reason: 'l’observateur de cycle de vie est retiré');
      expect(tester.takeException(), isNull);
      expect(harness.requests, 1);
    });

    testWidgets('déjà périmé au premier rendu : périmé d’emblée et aucun réveil', (tester) async {
      final harness = _Harness([_report(ttl: const Duration(minutes: 5))]);
      await harness.pump(tester);
      _expectStale();
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(days: 2));
      expect(harness.clockReads, reads);
      expect(harness.requests, 1);
    });

    testWidgets('échéance exactement égale à l’instant du rendu : périmé, aucun réveil', (tester) async {
      final harness = _Harness([_report(ttl: const Duration(minutes: 20))]); // expire à _now
      await harness.pump(tester);
      _expectStale();
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(hours: 1));
      expect(harness.clockReads, reads);
    });

    testWidgets('sans snapshot : aucun réveil, message d’absence inchangé', (tester) async {
      final harness = _Harness([_noSnapshotReport()]);
      await harness.pump(tester);
      expect(find.text('Coordonnées absentes'), findsOneWidget);
      final reads = harness.clockReads;
      await harness.advance(tester, const Duration(days: 2));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(find.text('Coordonnées absentes'), findsOneWidget);
      expect(find.textContaining('Prévision périmée'), findsNothing);
      expect(tester.takeException(), isNull);
      expect(harness.requests, 1);
      expect(harness.clockReads, greaterThanOrEqualTo(reads));
    });

    testWidgets('données de démonstration : au passage périmé, label fictif et source conservés', (tester) async {
      final harness = _Harness([_report(isDemo: true)]);
      await harness.pump(tester);
      expect(find.text('Données de démonstration'), findsOneWidget);
      expect(find.text('Prochaines heures · prévision fictive'), findsOneWidget);
      await harness.advanceTo(tester, _expiry);
      expect(find.text('Périmée'), findsOneWidget);
      expect(find.text('Données de démonstration'), findsNothing);
      expect(find.text('Données fictives'), findsOneWidget);
      expect(find.text('Source : Fournisseur fictif'), findsOneWidget);
      expect(find.textContaining('Prochaines heures'), findsNothing);
      expect(find.textContaining('Observation ·'), findsOneWidget);
      expect(find.text('Prévisions journalières'), findsOneWidget);
      expect(harness.requests, 1);
    });

    for (final (name, size) in [('mobile', const Size(320, 640)), ('bureau', const Size(1280, 900))]) {
      testWidgets('$name : passage périmé sans débordement ni nouvelle requête', (tester) async {
        final harness = _Harness([_report()]);
        await harness.pump(tester, size: size);
        _expectFresh();
        await harness.advanceTo(tester, _expiry);
        _expectStale();
        expect(tester.takeException(), isNull);
        expect(harness.requests, 1);
      });
    }
  });
}
