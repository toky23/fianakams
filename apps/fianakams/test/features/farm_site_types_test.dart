import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/farms/presentation/farms_screen.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/weather/domain/weather.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _orgId = '00000000-0000-4000-8000-000000000b01';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// Fiche de site entièrement fictive ; `siteType` absent par défaut, comme une réponse historique.
Map<String, dynamic> _farmJson({
  int n = 1,
  Object? siteType = _absent,
  Object? activities = const <String>[],
  List<String> roles = const ['employee'],
}) => {
  'farm': {
    'id': _id(n),
    'organizationId': _orgId,
    if (!identical(siteType, _absent)) 'siteType': siteType,
    'name': 'Site fictif $n',
    'region': 'Région fictive',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': 'Indian/Antananarivo',
    'activities': activities,
    'isFictitious': true,
  },
  'access': {'roles': roles, 'financeAccess': 'none', 'viaOrganization': false},
};

const _absent = Object();

MyFarm _farm({
  Object? siteType = _absent,
  Object? activities = const <String>[],
  List<String> roles = const ['employee'],
}) => MyFarm.fromJson(_farmJson(siteType: siteType, activities: activities, roles: roles));

void main() {
  group('activités : lecture tolérante des fiches', () {
    test('activités agricoles historiques, libellés conservés', () {
      final farm = _farm(activities: ['crops', 'poultry', 'pigs']).farm;
      expect(farm.activities, [Activity.crops, Activity.poultry, Activity.pigs]);
      expect(farm.activities.map((a) => a.label), ['Cultures', 'Poules pondeuses', 'Porcs']);
      expect(farm.activities.every((a) => a.isAgricultural), isTrue);
    });

    test('les six autres activités sont reconnues, en français, jamais agricoles', () {
      final farm = _farm(activities: ['construction', 'lodging', 'rental', 'event', 'catering', 'leisure']).farm;
      expect(farm.activities, [
        Activity.construction,
        Activity.lodging,
        Activity.rental,
        Activity.event,
        Activity.catering,
        Activity.leisure,
      ]);
      expect(farm.activities.map((a) => a.label), [
        'Construction',
        'Hébergement',
        'Location',
        'Séminaires et événements',
        'Restauration',
        'Activités de loisir',
      ]);
      expect(farm.activities.any((a) => a.isAgricultural), isFalse);
    });

    test('site sans activité : liste vide, aucune activité agricole fabriquée', () {
      final farm = _farm(activities: <String>[]).farm;
      expect(farm.activities, isEmpty);
      expect(farm.activities.any((a) => a.isAgricultural), isFalse);
    });

    test('activités mixtes agricoles et non agricoles, ordre conservé', () {
      final farm = _farm(activities: ['lodging', 'crops', 'catering']).farm;
      expect(farm.activities, [Activity.lodging, Activity.crops, Activity.catering]);
      expect(farm.activities.where((a) => a.isAgricultural), [Activity.crops]);
    });

    test('un texte inconnu devient « Activité non reconnue », non agricole, sans faire disparaître le site', () {
      final directory = FarmDirectory.fromJson({
        'items': [
          _farmJson(n: 1, activities: ['crops']),
          _farmJson(n: 2, activities: ['futur_metier']),
          _farmJson(n: 3, activities: ['crops', 'inconnu', 'lodging', 'autre']),
        ],
        'canConsolidate': false,
      });
      expect(directory.farms.length, 3);
      final unknownOnly = directory.byId(_id(2))!.farm;
      expect(unknownOnly.activities, [Activity.unknown]);
      expect(unknownOnly.activities.single.label, 'Activité non reconnue');
      expect(unknownOnly.activities.single.isAgricultural, isFalse);
      // Inconnus regroupés en un seul, les valeurs connues sont conservées.
      expect(directory.byId(_id(3))!.farm.activities, [Activity.crops, Activity.unknown, Activity.lodging]);
    });

    test('la casse ou les espaces ne rapprochent pas une valeur d’une activité connue', () {
      final farm = _farm(activities: ['Crops', ' poultry', 'PIGS', '', 'Lodging']).farm;
      expect(farm.activities, [Activity.unknown]);
    });

    test('les doublons connus ne sont affichés qu’une fois', () {
      expect(_farm(activities: ['lodging', 'crops', 'lodging']).farm.activities, [Activity.lodging, Activity.crops]);
    });

    test('un élément qui n’est pas un texte reste une erreur de format', () {
      expect(() => _farm(activities: [1]), throwsA(isA<TypeError>()));
      expect(() => _farm(activities: [null]), throwsA(isA<TypeError>()));
    });

    test('la lecture stricte d’une activité reste inchangée (tâches, météo)', () {
      expect(Activity.fromJson('crops'), Activity.crops);
      expect(Activity.fromJson('poultry'), Activity.poultry);
      expect(Activity.fromJson('pigs'), Activity.pigs);
      for (final value in ['lodging', 'construction', 'futur_metier', '']) {
        expect(() => Activity.fromJson(value), throwsFormatException, reason: value);
      }
    });

    test('la suggestion météo reste stricte ; la tâche lit les neuf activités et refuse le reste', () {
      final suggestion = {
        'id': 's',
        'ruleId': _id(9),
        'farmId': _id(1),
        'activity': 'lodging',
        'label': 'Suggestion fictive',
        'explanation': 'Explication fictive',
        'window': {'startDate': '2026-11-02', 'endDate': '2026-11-03'},
        'relatedTaskIds': <String>[],
        'isExampleThreshold': true,
      };
      expect(() => WeatherSuggestion.fromJson(suggestion), throwsFormatException);
      expect(WeatherSuggestion.fromJson({...suggestion, 'activity': 'crops'}).activity, Activity.crops);
      final task = {
        'id': _id(7),
        'organizationId': _orgId,
        'farmId': _id(1),
        'activity': 'lodging',
        'title': 'Tâche fictive',
        'assigneeUserId': _id(8),
        'localDate': '2026-11-02',
        'priority': 'normal',
        'status': 'todo',
      };
      for (final value in ['construction', 'lodging', 'rental', 'event', 'catering', 'leisure']) {
        expect(
          () => WeatherSuggestion.fromJson({...suggestion, 'activity': value}),
          throwsFormatException,
          reason: 'météo : $value',
        );
        expect(TaskItem.fromJson({...task, 'activity': value}).activity, Activity.fromJsonOrUnknown(value));
      }
      expect(TaskItem.fromJson(task).activity, Activity.lodging);
      expect(TaskItem.fromJson({...task, 'activity': 'pigs'}).activity, Activity.pigs);
      expect(() => TaskItem.fromJson({...task, 'activity': 'futur'}), throwsFormatException);
    });
  });

  group('siteType : facultatif, jamais déduit', () {
    test('absent d’une réponse historique : null, et non « agricole »', () {
      final farm = _farm(activities: ['crops']).farm;
      expect(farm.siteType, isNull);
    });

    test('null explicite : traité comme absent', () {
      expect(_farm(siteType: null, activities: ['crops']).farm.siteType, isNull);
    });

    test('les quatre valeurs sont reconnues avec un libellé français', () {
      final expected = {
        'agricultural': (SiteType.agricultural, 'Ferme agricole'),
        'lodging': (SiteType.lodging, 'Hébergement'),
        'residential': (SiteType.residential, 'Immobilier résidentiel'),
        'mixed': (SiteType.mixed, 'Site mixte'),
      };
      for (final entry in expected.entries) {
        final farm = _farm(siteType: entry.key).farm;
        expect(farm.siteType, entry.value.$1, reason: entry.key);
        expect(farm.siteType!.label, entry.value.$2, reason: entry.key);
      }
    });

    test('un type inconnu devient « Type de site non reconnu », jamais agricole, sans perdre le site', () {
      for (final value in ['futur_type', '', 'Agricultural', ' mixed']) {
        final farm = _farm(siteType: value, activities: ['crops']).farm;
        expect(farm.siteType, SiteType.unknown, reason: value);
        expect(farm.siteType, isNot(SiteType.agricultural), reason: value);
        expect(farm.name, 'Site fictif 1');
      }
      expect(SiteType.unknown.label, 'Type de site non reconnu');
    });

    test('un type qui n’est pas un texte reste une erreur de format', () {
      expect(() => _farm(siteType: 3), throwsA(isA<TypeError>()));
    });

    test('combinaisons : le type et les activités sont indépendants', () {
      final lodgingWithCrops = _farm(siteType: 'lodging', activities: ['crops']).farm;
      expect(lodgingWithCrops.siteType, SiteType.lodging);
      expect(lodgingWithCrops.activities, [Activity.crops]);

      final agriculturalWithout = _farm(siteType: 'agricultural', activities: <String>[]).farm;
      expect(agriculturalWithout.siteType, SiteType.agricultural);
      expect(agriculturalWithout.activities, isEmpty);

      final mixed = _farm(siteType: 'mixed', activities: ['pigs', 'lodging', 'futur']).farm;
      expect(mixed.activities, [Activity.pigs, Activity.lodging, Activity.unknown]);

      final residential = _farm(siteType: 'residential', activities: ['rental']).farm;
      expect(residential.activities, [Activity.rental]);
    });
  });

  group('aucun droit déduit du type ni des activités', () {
    test('rôles, garde isManager et finance ne dépendent ni du type ni des activités', () {
      final types = <Object?>[_absent, null, 'agricultural', 'lodging', 'residential', 'mixed', 'futur_type'];
      final activitySets = <List<String>>[
        [],
        ['crops', 'poultry', 'pigs'],
        ['lodging', 'event'],
        ['crops', 'catering'],
        ['futur'],
      ];
      for (final type in types) {
        for (final activities in activitySets) {
          final employee = _farm(siteType: type, activities: activities, roles: ['employee']);
          expect(employee.isManager, isFalse, reason: '$type / $activities');
          expect(employee.roles, [FarmRole.employee], reason: '$type / $activities');
          expect(employee.financeAccess, FinanceAccess.none, reason: '$type / $activities');
          expect(employee.viaOrganization, isFalse, reason: '$type / $activities');

          final manager = _farm(siteType: type, activities: activities, roles: ['manager']);
          expect(manager.isManager, isTrue, reason: '$type / $activities');
        }
      }
    });

    test('la fiche ne porte aucun accès à un domaine', () {
      final farm = _farm(siteType: 'lodging', activities: ['construction', 'lodging']);
      // `MyFarm` n'expose que rôles, finance et accès hérité : aucun domaine n'est déduit.
      expect(farm.roles, [FarmRole.employee]);
      expect(farm.financeAccess, FinanceAccess.none);
    });
  });

  group('affichage de la liste des fermes', () {
    Future<void> pump(WidgetTester tester, List<Map<String, dynamic>> items) async {
      tester.view.physicalSize = const Size(1400, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({'items': items, 'canConsolidate': false}),
            ),
            farmLandsProvider.overrideWith((ref, farmId) async => const <Land>[]),
          ],
          child: const MaterialApp(home: FarmsScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('réponse historique : aucun badge de type, activités agricoles affichées', (tester) async {
      await pump(tester, [
        _farmJson(activities: ['crops', 'poultry']),
      ]);
      expect(find.text('Site fictif 1'), findsOneWidget);
      expect(find.text('Cultures'), findsOneWidget);
      expect(find.text('Poules pondeuses'), findsOneWidget);
      for (final type in SiteType.values) {
        expect(find.text(type.label), findsNothing, reason: type.name);
      }
    });

    testWidgets('sites sans activité agricole et activités non reconnues restent listés', (tester) async {
      await pump(tester, [
        _farmJson(n: 1, siteType: 'lodging', activities: ['lodging', 'catering']),
        _farmJson(n: 2, siteType: 'residential', activities: <String>[]),
        _farmJson(n: 3, siteType: 'futur_type', activities: ['futur_a', 'futur_b']),
        _farmJson(n: 4, siteType: 'mixed', activities: ['crops', 'event']),
      ]);
      expect(find.text('Site fictif 1'), findsOneWidget);
      expect(find.text('Site fictif 2'), findsOneWidget);
      expect(find.text('Site fictif 3'), findsOneWidget);
      expect(find.text('Site fictif 4'), findsOneWidget);
      expect(find.text('Hébergement'), findsNWidgets(2), reason: 'type lodging + activité lodging');
      expect(find.text('Restauration'), findsOneWidget);
      expect(find.text('Immobilier résidentiel'), findsOneWidget);
      expect(find.text('Type de site non reconnu'), findsOneWidget);
      expect(find.text('Activité non reconnue'), findsOneWidget, reason: 'inconnus regroupés');
      expect(find.text('Site mixte'), findsOneWidget);
      expect(find.text('Séminaires et événements'), findsOneWidget);
      expect(find.text('Cultures'), findsOneWidget, reason: 'seule la ferme 4 est agricole');
      expect(find.text('Ferme agricole'), findsNothing);
    });
  });
}
