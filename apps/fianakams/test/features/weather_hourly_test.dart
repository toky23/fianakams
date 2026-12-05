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

/// 12:00 UTC = 15:00 à Madagascar (UTC+3).
final _now = DateTime.utc(2026, 11, 2, 12);

String _iso(DateTime instant) => instant.toUtc().toIso8601String();

/// Échéance fictive à [hours] heures de [_now] (ou de [from]).
Map<String, dynamic> _slot(int hours, {DateTime? from, Map<String, dynamic> extra = const {}}) => {
  'validAt': _iso((from ?? _now).add(Duration(hours: hours))),
  'temperatureC': 20.0 + hours,
  'humidityPct': 60 + hours,
  'windKmh': 10 + hours,
  'precipitationMm': 0.5,
  'precipitationProbabilityPct': 30,
  ...extra,
};

Map<String, dynamic> _snapshotJson({
  Object? hourly = const <Object?>[],
  bool isDemo = false,
  DateTime? fetchedAt,
  Duration ttl = const Duration(hours: 3),
  String timezone = 'Indian/Antananarivo',
  Map<String, String>? units,
}) {
  final fetched = fetchedAt ?? _now.subtract(const Duration(minutes: 20));
  return {
    'provider': {'id': 'fake', 'name': 'Fournisseur fictif', 'attribution': null},
    'isDemo': isDemo,
    'latitude': '-18.9',
    'longitude': '47.5',
    'timezone': timezone,
    'fetchedAt': _iso(fetched),
    'issuedAt': null,
    'expiresAt': _iso(fetched.add(ttl)),
    'units': units ?? {'temperature': '°C', 'precipitation': 'mm', 'wind': 'km/h', 'humidity': '%', 'probability': '%'},
    'observation': {
      'observedAt': _iso(_now.subtract(const Duration(minutes: 30))),
      'temperatureC': 24.5,
      'humidityPct': 68,
      'windKmh': 9,
      'precipitationMm': 0,
    },
    'hourly': hourly,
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
  };
}

Map<String, dynamic> _reportJson(Map<String, dynamic>? snapshot, {String availability = 'available'}) => {
  'farmId': 'farm-1',
  'landId': null,
  'availability': availability,
  'location': {'latitude': '-18.9', 'longitude': '47.5', 'isExample': true, 'source': 'farm'},
  'message': null,
  'snapshot': snapshot,
  'suggestions': <Object?>[],
};

WeatherReport _report({Object? hourly = const <Object?>[], bool isDemo = false, Duration? ttl, String? tz}) =>
    WeatherReport.fromJson(
      _reportJson(
        _snapshotJson(
          hourly: hourly,
          isDemo: isDemo,
          ttl: ttl ?? const Duration(hours: 3),
          timezone: tz ?? 'Indian/Antananarivo',
        ),
      ),
    );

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

Future<void> _pumpPanel(
  WidgetTester tester,
  WeatherReport report, {
  Size size = const Size(400, 800),
  DateTime? now,
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        clockProvider.overrideWithValue(() => now ?? _now),
        weatherProvider.overrideWith((ref, site) async => report),
        farmLandsProvider.overrideWith((ref, farmId) async => const <Land>[]),
      ],
      child: MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: MediaQueryData(size: size, textScaler: TextScaler.linear(textScale)),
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

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('HourlyForecast : lecture', () {
    test('valeurs complètes conservées', () {
      final slot = HourlyForecast.tryParse(_slot(1))!;
      expect(slot.validAt, DateTime.utc(2026, 11, 2, 13));
      expect(slot.temperatureC, 21);
      expect(slot.humidityPct, 61);
      expect(slot.windKmh, 11);
      expect(slot.precipitationMm, 0.5);
      expect(slot.precipitationProbabilityPct, 30);
    });

    test('valeurs nulles, absentes ou de mauvais type : jamais remplacées par zéro', () {
      final slot = HourlyForecast.tryParse({
        'validAt': '2026-11-02T13:00:00Z',
        'temperatureC': null,
        'humidityPct': 'beaucoup',
        'windKmh': true,
        'precipitationProbabilityPct': <Object?>[],
      })!;
      expect(slot.temperatureC, isNull);
      expect(slot.humidityPct, isNull);
      expect(slot.windKmh, isNull);
      expect(slot.precipitationMm, isNull);
      expect(slot.precipitationProbabilityPct, isNull);
    });

    test('valeurs hors plage physique ou non finies ignorées valeur par valeur', () {
      final slot = HourlyForecast.tryParse(
        _slot(
          1,
          extra: {'humidityPct': 140, 'windKmh': -3, 'precipitationMm': double.nan, 'precipitationProbabilityPct': -1},
        ),
      )!;
      expect(slot.humidityPct, isNull);
      expect(slot.windKmh, isNull);
      expect(slot.precipitationMm, isNull);
      expect(slot.precipitationProbabilityPct, isNull);
      expect(slot.temperatureC, 21, reason: 'les autres valeurs de l’échéance sont conservées');
    });

    test('zéro valide conservé', () {
      final slot = HourlyForecast.tryParse(_slot(1, extra: {'precipitationMm': 0, 'precipitationProbabilityPct': 0}))!;
      expect(slot.precipitationMm, 0);
      expect(slot.precipitationProbabilityPct, 0);
    });

    test('décalage explicite converti vers l’instant UTC équivalent', () {
      expect(HourlyForecast.parseTimestamp('2026-11-02T15:00:00+03:00'), DateTime.utc(2026, 11, 2, 12));
      expect(HourlyForecast.parseTimestamp('2026-11-02T12:00:00.000Z'), DateTime.utc(2026, 11, 2, 12));
      expect(HourlyForecast.parseTimestamp('2026-11-02T12:00Z'), DateTime.utc(2026, 11, 2, 12));
      expect(HourlyForecast.parseTimestamp('2026-11-02T07:30:00-04:30'), DateTime.utc(2026, 11, 2, 12));
    });

    test('horodatage malformé ou sans fuseau : créneau ignoré, jamais lu en heure locale du Mac', () {
      for (final value in <Object?>[
        null,
        42,
        true,
        '',
        'demain',
        '2026-11-02',
        '2026-11-02T12:00:00',
        '2026-11-02T12:00',
        '2026-11-02 12:00:00Z',
        '2026-11-02T12:00:00+0300',
        '2026-11-02T12:00:00+03',
        '2026-11-02T24:00:00Z',
        '2026-11-02T12:60:00Z',
        '2026-11-02T12:00:60Z',
        '2026-13-02T12:00:00Z',
        '2026-02-31T12:00:00Z',
        '2026-11-02T12:00:00+24:00',
        ' 2026-11-02T12:00:00Z',
        '2026-11-02T12:00:00Z\n',
      ]) {
        expect(HourlyForecast.tryParse({..._slot(1), 'validAt': value}), isNull, reason: '$value');
      }
      expect(HourlyForecast.tryParse(<String, Object?>{..._slot(1)}..remove('validAt')), isNull);
    });

    test('éléments non objets ignorés, les créneaux valides voisins sont conservés', () {
      final list = HourlyForecast.listFromJson([
        _slot(1),
        'texte',
        null,
        42,
        <Object?>[],
        {..._slot(2), 'validAt': 'invalide'},
        _slot(3),
      ]);
      expect(list.map((s) => s.validAt.hour), [13, 15]);
    });

    test('hourly absent, nul ou inutilisable : liste vide sans exception', () {
      for (final value in <Object?>[null, 'x', 7, <String, Object?>{}, true]) {
        expect(HourlyForecast.listFromJson(value), isEmpty);
      }
    });

    test('un snapshot sans hourly, avec hourly nul ou inutilisable garde observation et jours', () {
      final base = _snapshotJson();
      for (final snapshot in <Map<String, dynamic>>[
        {...base}..remove('hourly'),
        {...base, 'hourly': null},
        {...base, 'hourly': 'cassé'},
        {
          ...base,
          'hourly': <Object?>[null, 'x'],
        },
      ]) {
        final parsed = WeatherSnapshot.fromJson(snapshot);
        expect(parsed.hourly, isEmpty);
        expect(parsed.observation?.temperatureC, 24.5);
        expect(parsed.daily.single.date, '2026-11-02');
      }
    });
  });

  group('WeatherReport.upcomingHourlyAt', () {
    test('six échéances au plus, futures, par ordre chronologique même si reçues en désordre', () {
      final report = _report(
        hourly: [
          for (final h in [9, 3, 1, 8, 5, 2, 7, 4, 6, 10]) _slot(h),
        ],
      );
      final slots = report.upcomingHourlyAt(_now);
      expect(slots.map((s) => s.validAt.hour), [13, 14, 15, 16, 17, 18]);
    });

    test('heures passées exclues, l’échéance exactement à l’instant courant est conservée', () {
      final report = _report(hourly: [_slot(-3), _slot(-1), _slot(0), _slot(1)]);
      expect(report.upcomingHourlyAt(_now).map((s) => s.validAt.hour), [12, 13]);
      expect(
        report.upcomingHourlyAt(_now.add(const Duration(seconds: 1))).map((s) => s.validAt.hour),
        [13],
        reason: 'une seconde plus tard, 12:00 est passée',
      );
    });

    test('moins de six échéances disponibles : seulement celles-là, rien de comblé', () {
      final report = _report(hourly: [_slot(1), _slot(2)]);
      expect(report.upcomingHourlyAt(_now), hasLength(2));
    });

    test('doublons d’un même instant écartés', () {
      final report = _report(
        hourly: [
          _slot(1),
          _slot(1, extra: {'temperatureC': 99.0}),
          _slot(2),
        ],
      );
      final slots = report.upcomingHourlyAt(_now);
      expect(slots, hasLength(2));
      expect(slots.first.temperatureC, 21);
    });

    test('créneau malformé ignoré sans réduire les créneaux valides', () {
      final report = _report(
        hourly: [
          {..._slot(1), 'validAt': '2026-11-02T13:00:00'},
          _slot(2),
          _slot(3),
        ],
      );
      expect(report.upcomingHourlyAt(_now).map((s) => s.validAt.hour), [14, 15]);
    });

    test('mêmes échéances exprimées avec un autre décalage : même résultat', () {
      final report = _report(
        hourly: [
          {..._slot(1), 'validAt': '2026-11-02T16:00:00+03:00'},
          {..._slot(2), 'validAt': '2026-11-02T14:00:00Z'},
        ],
      );
      expect(report.upcomingHourlyAt(_now).map((s) => s.validAt), [
        DateTime.utc(2026, 11, 2, 13),
        DateTime.utc(2026, 11, 2, 14),
      ]);
    });

    test('copie périmée : aucune échéance, même si des créneaux sont encore futurs', () {
      final report = _report(hourly: [_slot(1), _slot(2)], ttl: const Duration(minutes: 10));
      expect(report.stateAt(_now), WeatherDisplayState.stale);
      expect(report.upcomingHourlyAt(_now), isEmpty);
    });

    test('péremption réévaluée à l’instant d’usage', () {
      final report = _report(hourly: [_slot(1), _slot(2), _slot(3)], ttl: const Duration(hours: 1));
      expect(report.upcomingHourlyAt(_now), isNotEmpty);
      expect(report.upcomingHourlyAt(_now.add(const Duration(hours: 1))), isEmpty);
    });

    test('snapshot absent ou état d’erreur : aucune échéance', () {
      expect(WeatherReport.fromJson(_reportJson(null, availability: 'no_coordinates')).upcomingHourlyAt(_now), isEmpty);
      final error = WeatherReport.fromJson(
        _reportJson(_snapshotJson(hourly: [_slot(1)]), availability: 'provider_error'),
      );
      expect(error.upcomingHourlyAt(_now), isEmpty);
    });

    test('limite personnalisée respectée', () {
      final report = _report(hourly: [for (var h = 1; h <= 5; h++) _slot(h)]);
      expect(report.upcomingHourlyAt(_now, limit: 2), hasLength(2));
    });
  });

  group('local_time : heure murale', () {
    test('localTimeIn applique le décalage du fuseau du site et change de jour', () {
      final instant = DateTime.utc(2026, 11, 2, 21);
      expect(localTimeIn('Indian/Antananarivo', instant), '00:00');
      expect(localDateIn('Indian/Antananarivo', instant), '2026-11-03');
      expect(localTimeIn('UTC', instant), '21:00');
    });
  });

  group('WeatherPanel : prochaines heures', () {
    testWidgets('affiche six échéances au fuseau du site avec unités, probabilité et section distincte', (
      tester,
    ) async {
      final report = _report(hourly: [for (var h = 1; h <= 8; h++) _slot(h)]);
      await _pumpPanel(tester, report);
      expect(find.text('Prochaines heures · prévision'), findsOneWidget);
      expect(find.text('Heures en heure de Madagascar, UTC+3'), findsOneWidget);
      // 13:00Z -> 16:00 local … 18:00Z -> 21:00 local.
      for (final time in ['16:00', '17:00', '18:00', '19:00', '20:00', '21:00']) {
        expect(find.text(time), findsOneWidget, reason: time);
      }
      expect(find.text('22:00'), findsNothing, reason: 'sixième échéance au plus');
      expect(find.text('13:00'), findsNothing, reason: 'pas d’affichage à l’heure du Mac ni en UTC');
      expect(find.text('21 °C'), findsOneWidget);
      expect(find.text('61 %'), findsOneWidget);
      expect(find.text('11 km/h'), findsOneWidget);
      expect(find.text('0,5 mm (probabilité 30 %)'), findsNWidgets(6));
      expect(find.text('Observation · il y a 30 min'), findsOneWidget, reason: 'observation distincte, inchangée');
      expect(find.text('Prévisions journalières'), findsOneWidget);
    });

    testWidgets('changement de jour : date affichée avant la première échéance du nouveau jour', (tester) async {
      // 18:00Z = 21:00 local ; les échéances suivantes passent minuit local (21:00Z).
      final from = DateTime.utc(2026, 11, 2, 18);
      final report = WeatherReport.fromJson(
        _reportJson(
          _snapshotJson(
            hourly: [for (var h = 1; h <= 7; h++) _slot(h, from: from)],
            fetchedAt: from.subtract(const Duration(minutes: 20)),
          ),
        ),
      );
      await _pumpPanel(tester, report, now: from);
      expect(find.byKey(const ValueKey('hourly-day-2026-11-02')), findsOneWidget);
      expect(find.byKey(const ValueKey('hourly-day-2026-11-03')), findsOneWidget);
      expect(find.text('2 nov. 2026'), findsOneWidget);
      expect(find.text('3 nov. 2026'), findsOneWidget);
      for (final time in ['22:00', '23:00', '00:00', '01:00', '02:00', '03:00']) {
        expect(find.text(time), findsOneWidget, reason: time);
      }
      final firstDay = tester.getTopLeft(find.text('2 nov. 2026')).dy;
      final midnight = tester.getTopLeft(find.text('00:00')).dy;
      final nextDay = tester.getTopLeft(find.text('3 nov. 2026')).dy;
      expect(firstDay, lessThan(tester.getTopLeft(find.text('22:00')).dy));
      expect(nextDay, lessThan(midnight));
      expect(tester.getTopLeft(find.text('23:00')).dy, lessThan(nextDay));
    });

    testWidgets('valeurs absentes signalées « non fournie », jamais inventées', (tester) async {
      final report = _report(
        hourly: [
          _slot(
            1,
            extra: {
              'temperatureC': null,
              'humidityPct': null,
              'windKmh': null,
              'precipitationMm': null,
              'precipitationProbabilityPct': null,
            },
          ),
          _slot(2, extra: {'precipitationMm': null}),
        ],
      );
      await _pumpPanel(tester, report);
      expect(
        find.text('non fournie'),
        findsNWidgets(4),
        reason: 'température, humidité, vent et pluie de la 1re échéance',
      );
      expect(find.text('non fournie (probabilité 30 %)'), findsOneWidget, reason: 'probabilité seule rapportée');
      expect(find.textContaining('0 °C'), findsNothing);
      expect(find.textContaining('(probabilité non fournie)'), findsNothing, reason: 'pas de probabilité indisponible');
    });

    testWidgets('unités du snapshot réutilisées', (tester) async {
      final report = WeatherReport.fromJson(
        _reportJson(
          _snapshotJson(
            hourly: [_slot(1)],
            units: {'temperature': '°F', 'precipitation': 'in', 'wind': 'mph', 'humidity': 'pct', 'probability': 'pct'},
          ),
        ),
      );
      await _pumpPanel(tester, report);
      expect(find.text('21 °F'), findsOneWidget);
      expect(find.text('11 mph'), findsOneWidget);
      expect(find.text('61 pct'), findsOneWidget);
      expect(find.text('0,5 in (probabilité 30 pct)'), findsOneWidget);
    });

    testWidgets('données fictives : prévision explicitement fictive, badge de démonstration conservé', (tester) async {
      await _pumpPanel(tester, _report(hourly: [_slot(1)], isDemo: true));
      expect(find.text('Prochaines heures · prévision fictive'), findsOneWidget);
      expect(find.text('Données de démonstration'), findsOneWidget);
      expect(find.text('Source : Fournisseur fictif'), findsOneWidget);
    });

    testWidgets('copie périmée : section masquée, message de péremption conservé, reste du panneau inchangé', (
      tester,
    ) async {
      await _pumpPanel(tester, _report(hourly: [_slot(1), _slot(2)], ttl: const Duration(minutes: 10)));
      expect(find.text('Périmée'), findsOneWidget);
      expect(find.textContaining('Prévision périmée : à ne pas utiliser pour décider'), findsOneWidget);
      expect(find.textContaining('Prochaines heures'), findsNothing);
      expect(find.text('16:00'), findsNothing);
      expect(find.text('Observation · il y a 30 min'), findsOneWidget);
      expect(find.text('Prévisions journalières'), findsOneWidget);
    });

    testWidgets('hourly vide, absent ou inutilisable : message discret, observation et jours intacts', (tester) async {
      for (final hourly in <Object?>[
        <Object?>[],
        null,
        'cassé',
        <Object?>['x', null],
      ]) {
        await _pumpPanel(tester, _report(hourly: hourly));
        expect(find.text('Prochaines heures · prévision'), findsOneWidget);
        expect(find.textContaining('Aucune prévision horaire disponible'), findsOneWidget);
        expect(find.text('Observation · il y a 30 min'), findsOneWidget);
        expect(find.text('Prévisions journalières'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('uniquement des créneaux passés ou malformés : aucun affichage de créneau', (tester) async {
      await _pumpPanel(
        tester,
        _report(
          hourly: [
            _slot(-2),
            _slot(-1),
            {..._slot(1), 'validAt': '2026-11-02T13:00:00'},
          ],
        ),
      );
      expect(find.textContaining('Aucune prévision horaire disponible'), findsOneWidget);
      expect(find.text('13:00'), findsNothing);
      expect(find.text('16:00'), findsNothing);
    });

    testWidgets('mobile, tablette et bureau sans débordement, avec grande taille de texte', (tester) async {
      final report = _report(hourly: [for (var h = 1; h <= 7; h++) _slot(h)]);
      for (final size in [const Size(320, 640), const Size(400, 800), const Size(800, 1000), const Size(1280, 900)]) {
        for (final scale in [1.0, 2.0]) {
          await _pumpPanel(tester, report, size: size, textScale: scale);
          expect(tester.takeException(), isNull, reason: '$size x$scale');
          expect(find.text('16:00'), findsOneWidget);
          expect(find.text('21:00'), findsOneWidget);
        }
      }
    });

    testWidgets('aucune suggestion supplémentaire : la section horaire n’ajoute ni bouton ni suggestion', (
      tester,
    ) async {
      await _pumpPanel(
        tester,
        _report(
          hourly: [
            for (var h = 1; h <= 6; h++) _slot(h, extra: {'precipitationMm': 50}),
          ],
        ),
      );
      expect(find.text('Suggestions à examiner'), findsNothing);
      expect(find.byType(FilledButton), findsNothing);
      expect(find.byType(OutlinedButton), findsNothing);
    });
  });
}
