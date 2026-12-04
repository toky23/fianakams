import 'package:fianakams/features/land_acquisitions/data/land_acquisitions_repository.dart';
import 'package:fianakams/features/land_acquisitions/domain/land_acquisition.dart';
import 'package:fianakams/features/land_acquisitions/presentation/acquisition_follow_ups_section.dart';
import 'package:fianakams/features/land_acquisitions/presentation/land_acquisition_detail_screen.dart';
import 'package:fianakams/features/organization/domain/organization.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _id = 'dossier-fictif-relances';
const _stepA = 'etape-fictive-a';
const _stepB = 'etape-fictive-b';
const _unknownStep = 'reference-non-autorisee-xyz';
const _labelA = 'Démarche fictive Alpha';
const _labelB = 'Démarche fictive Bravo';

Map<String, dynamic> _followUp(String action, String date, {String? stepId, String? next}) => {
  'stepId': stepId,
  'date': date,
  'action': action,
  'nextFollowUpDate': next,
};

/// Relances fictives, volontairement dans le désordre. Ordre attendu (antéchronologique, ordre fourni
/// conservé à date égale) : Courrier, Relance bis, Point, Appel mairie, Appel référent, Visite.
List<Map<String, dynamic>> _defaultFollowUps() => [
  _followUp('Appel mairie', '2026-03-10', stepId: _stepA, next: '2026-04-01'),
  _followUp('Visite terrain', '2026-01-15', next: '2026-02-01'),
  _followUp('Courrier notaire', '2026-05-02', stepId: _stepB),
  _followUp('Appel référent', '2026-02-11', stepId: _unknownStep, next: '  '),
  _followUp('Point famille', '2026-04-20'),
  _followUp('Relance bis', '2026-05-02', stepId: _stepA),
];

const _allOrdered = [
  'Courrier notaire',
  'Relance bis',
  'Point famille',
  'Appel mairie',
  'Appel référent',
  'Visite terrain',
];

LandAcquisitionDetail _detail({List<Map<String, dynamic>>? followUps}) => LandAcquisitionDetail.fromJson({
  'id': _id,
  'reference': 'ACQ-FICTIF-R',
  'name': 'Terrain fictif',
  'region': 'Région fictive',
  'commune': 'Commune fictive',
  'destinationFarm': null,
  'status': 'procedures',
  'operationalAvailability': 'not_declared',
  'announcedSurfaceHa': null,
  'measuredSurfaceHa': null,
  'progress': {
    'applicableSteps': 2,
    'doneSteps': 0,
    'blockedSteps': 0,
    'waitingSteps': 0,
    'overdueSteps': 0,
    'percentDone': 0,
    'nextDueDate': null,
  },
  'announcedSurfaceSource': null,
  'measuredSurfaceSource': null,
  'availabilityDeclaration': {'declaredAt': null},
  'closure': null,
  'steps': [
    {
      'id': _stepA,
      'label': _labelA,
      'order': 1,
      'status': 'in_progress',
      'dueDate': null,
      'actualDate': null,
      'blockedReason': null,
    },
    {
      'id': _stepB,
      'label': _labelB,
      'order': 2,
      'status': 'todo',
      'dueDate': null,
      'actualDate': null,
      'blockedReason': null,
    },
  ],
  'followUps': followUps ?? _defaultFollowUps(),
  'parties': <Map<String, dynamic>>[],
  'documents': <Map<String, dynamic>>[],
  'access': {'financeRead': false, 'documentsRead': false},
});

const _organization = MyOrganization(
  organization: Organization(
    id: 'org-fictive',
    name: 'Entreprise fictive',
    currencyCode: 'MGA',
    currencyDecimals: 0,
    timezone: 'UTC',
    isFictitious: true,
  ),
  roles: [Role.admin],
);

Future<void> _pump(WidgetTester tester, LandAcquisitionDetail value) async {
  await initializeDateFormatting('fr');
  tester.view.physicalSize = const Size(1400, 3200);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        currentOrganizationProvider.overrideWith((ref) async => _organization),
        landAcquisitionProvider(_id).overrideWith((ref) async => value),
      ],
      child: const MaterialApp(home: LandAcquisitionDetailScreen(acquisitionId: _id)),
    ),
  );
  await tester.pumpAndSettle();
}

/// Les seuls `ListTile` de la fiche de test sont les relances (aucun interlocuteur fictif).
List<String> _shownActions(WidgetTester tester) => [
  for (final tile in tester.widgetList<ListTile>(find.byType(ListTile))) (tile.title! as Text).data!,
];

Future<void> _pickDate(WidgetTester tester, FollowUpDateFilter value) async {
  final chip = find.byKey(Key('follow-up-date-filter-${value.name}'));
  await tester.ensureVisible(chip);
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

Future<void> _pickStep(WidgetTester tester, String label) async {
  final field = find.byKey(const Key('follow-up-step-filter'));
  await tester.ensureVisible(field);
  await tester.tap(find.descendant(of: field, matching: find.byType(TextField)));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(MenuItemButton, label).last);
  await tester.pumpAndSettle();
}

String _count(WidgetTester tester) => tester.widget<Text>(find.byKey(const Key('follow-up-count'))).data!;

void main() {
  group('filterFollowUps (fonction pure)', () {
    final followUps = _detail().followUps;

    List<String> actions({FollowUpStepFilter? step, FollowUpDateFilter? date}) => [
      for (final f in filterFollowUps(
        followUps,
        step: step ?? FollowUpStepFilter.all,
        date: date ?? FollowUpDateFilter.all,
      ))
        f.action,
    ];

    test('ordre antéchronologique, ordre fourni conservé à date égale', () {
      expect(actions(), _allOrdered);
    });

    test('combinaison démarche + date de suivi', () {
      const a = FollowUpStepFilter.step(_stepA);
      expect(actions(step: a, date: FollowUpDateFilter.withDate), ['Appel mairie']);
      expect(actions(step: a, date: FollowUpDateFilter.withoutDate), ['Relance bis']);
      expect(actions(step: FollowUpStepFilter.general, date: FollowUpDateFilter.withDate), ['Visite terrain']);
      expect(actions(step: FollowUpStepFilter.general, date: FollowUpDateFilter.withoutDate), ['Point famille']);
      expect(actions(step: const FollowUpStepFilter.step(_stepB), date: FollowUpDateFilter.withDate), isEmpty);
    });

    test('une date de suivi blanche équivaut à une absence de date', () {
      expect(actions(date: FollowUpDateFilter.withDate), ['Appel mairie', 'Visite terrain']);
      expect(actions(date: FollowUpDateFilter.withoutDate), contains('Appel référent'));
    });

    test('ne modifie pas la liste fournie', () {
      final before = [for (final f in followUps) f.action];
      filterFollowUps(followUps, date: FollowUpDateFilter.withDate);
      expect([for (final f in followUps) f.action], before);
    });
  });

  group('section Relances de la fiche', () {
    testWidgets('liste complète par défaut, plus récentes d’abord', (tester) async {
      await _pump(tester, _detail());
      expect(_shownActions(tester), _allOrdered);
      expect(_count(tester), '6 relance(s) affichée(s) sur 6');
      expect(find.byKey(const Key('follow-up-reset-filters')), findsNothing);
      expect(find.byKey(const Key('follow-up-no-match')), findsNothing);
    });

    testWidgets('filtre par présence de date de suivi', (tester) async {
      await _pump(tester, _detail());
      await _pickDate(tester, FollowUpDateFilter.withDate);
      expect(_shownActions(tester), ['Appel mairie', 'Visite terrain']);
      expect(_count(tester), '2 relance(s) affichée(s) sur 6');
      await _pickDate(tester, FollowUpDateFilter.withoutDate);
      expect(_shownActions(tester), ['Courrier notaire', 'Relance bis', 'Point famille', 'Appel référent']);
      await _pickDate(tester, FollowUpDateFilter.all);
      expect(_shownActions(tester), _allOrdered);
    });

    testWidgets('filtre par démarche, relances générales comprises', (tester) async {
      await _pump(tester, _detail());
      await _pickStep(tester, _labelA);
      expect(_shownActions(tester), ['Relance bis', 'Appel mairie']);
      await _pickStep(tester, 'Relances générales (sans démarche)');
      expect(_shownActions(tester), ['Point famille', 'Visite terrain']);
      await _pickStep(tester, 'Toutes les démarches');
      expect(_shownActions(tester), _allOrdered);
    });

    testWidgets('démarche et date de suivi se combinent', (tester) async {
      await _pump(tester, _detail());
      await _pickStep(tester, _labelA);
      await _pickDate(tester, FollowUpDateFilter.withDate);
      expect(_shownActions(tester), ['Appel mairie']);
      await _pickDate(tester, FollowUpDateFilter.withoutDate);
      expect(_shownActions(tester), ['Relance bis']);
      await _pickStep(tester, 'Relances générales (sans démarche)');
      expect(_shownActions(tester), ['Point famille']);
      await _pickDate(tester, FollowUpDateFilter.withDate);
      expect(_shownActions(tester), ['Visite terrain']);
    });

    testWidgets('remise à zéro depuis la barre de filtres', (tester) async {
      await _pump(tester, _detail());
      await _pickStep(tester, _labelB);
      await _pickDate(tester, FollowUpDateFilter.withoutDate);
      expect(_shownActions(tester), ['Courrier notaire']);

      final reset = find.byKey(const Key('follow-up-reset-filters'));
      await tester.ensureVisible(reset);
      await tester.tap(reset);
      await tester.pumpAndSettle();

      expect(_shownActions(tester), _allOrdered);
      expect(_count(tester), '6 relance(s) affichée(s) sur 6');
      expect(find.byKey(const Key('follow-up-reset-filters')), findsNothing);
      final chip = tester.widget<ChoiceChip>(find.byKey(const Key('follow-up-date-filter-all')));
      expect(chip.selected, isTrue);
      final dropdown = tester.widget<DropdownMenu<FollowUpStepFilter>>(find.byType(DropdownMenu<FollowUpStepFilter>));
      expect(dropdown.initialSelection, FollowUpStepFilter.all);
    });

    testWidgets('filtre sans résultat : message distinct et retour à la liste complète', (tester) async {
      await _pump(tester, _detail());
      await _pickStep(tester, _labelB);
      await _pickDate(tester, FollowUpDateFilter.withDate);

      expect(_shownActions(tester), isEmpty);
      expect(find.byKey(const Key('follow-up-no-match')), findsOneWidget);
      expect(find.text('Aucune relance ne correspond aux filtres'), findsOneWidget);
      expect(find.text('Aucune relance'), findsNothing);
      expect(_count(tester), '0 relance(s) affichée(s) sur 6');

      final showAll = find.byKey(const Key('follow-up-show-all'));
      await tester.ensureVisible(showAll);
      await tester.tap(showAll);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('follow-up-no-match')), findsNothing);
      expect(_shownActions(tester), _allOrdered);
    });

    testWidgets('fiche sans relance : liste vide, sans filtres ni message de filtre', (tester) async {
      await _pump(tester, _detail(followUps: []));
      expect(find.text('Aucune relance'), findsOneWidget);
      expect(find.text('Aucune relance n’est enregistrée sur cette fiche.'), findsOneWidget);
      expect(find.text('Aucune relance ne correspond aux filtres'), findsNothing);
      expect(find.byKey(const Key('follow-up-step-filter')), findsNothing);
      expect(find.byKey(const Key('follow-up-date-filter-all')), findsNothing);
      expect(find.byKey(const Key('follow-up-count')), findsNothing);
      expect(find.byType(ListTile), findsNothing);
    });

    testWidgets('relance générale distinguée, référence non autorisée jamais exposée', (tester) async {
      await _pump(tester, _detail());
      expect(find.textContaining('Relance générale (sans démarche)'), findsNWidgets(2));
      expect(find.textContaining('Démarche : $_labelA'), findsNWidgets(2));
      expect(find.textContaining('Démarche : $_labelB'), findsOneWidget);
      expect(find.textContaining('Démarche : non disponible pour votre accès'), findsOneWidget);
      expect(find.textContaining(_unknownStep), findsNothing);
      expect(find.textContaining(_stepA), findsNothing);
      expect(find.textContaining(_stepB), findsNothing);

      // La démarche inconnue n'est pas proposée au filtre.
      final field = find.byKey(const Key('follow-up-step-filter'));
      await tester.tap(find.descendant(of: field, matching: find.byType(TextField)));
      await tester.pumpAndSettle();
      // Le menu peut instancier chaque entrée deux fois (mesure de largeur) : on compare les libellés distincts.
      final labels = {
        for (final w in tester.widgetList<Text>(
          find.descendant(of: find.byType(MenuItemButton), matching: find.byType(Text)),
        ))
          w.data,
      };
      expect(labels, {'Toutes les démarches', 'Relances générales (sans démarche)', _labelA, _labelB});
      expect(find.textContaining(_unknownStep), findsNothing);
    });

    testWidgets('présence ou absence de date de suivi affichée sans la qualifier', (tester) async {
      await _pump(tester, _detail());
      Finder inTiles(String text) => find.descendant(of: find.byType(ListTile), matching: find.textContaining(text));
      expect(inTiles('Date de suivi indiquée : 1 avr. 2026'), findsOneWidget);
      expect(inTiles('Date de suivi indiquée : 1 févr. 2026'), findsOneWidget);
      expect(inTiles('Date de suivi indiquée :'), findsNWidgets(2));
      expect(inTiles('Sans date de suivi'), findsNWidgets(4));
      expect(find.text(followUpDateDisclaimer), findsOneWidget);
      for (final word in ['en retard', 'à faire', 'prochaine relance', 'échue']) {
        expect(inTiles(word), findsNothing, reason: word);
      }
    });
  });
}
