import 'package:fianakams/features/land_acquisitions/data/land_acquisitions_repository.dart';
import 'package:fianakams/features/land_acquisitions/domain/land_acquisition.dart';
import 'package:fianakams/features/land_acquisitions/presentation/land_acquisition_detail_screen.dart';
import 'package:fianakams/features/organization/domain/organization.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _id = 'dossier-fictif-1';
const _reason = 'Motif fictif conservé';

const _activeSuffix =
    'Démarches, paiement du vendeur et disponibilité sont suivis séparément : '
    'un vendeur intégralement payé ne signifie ni titre obtenu ni dossier clôturé.';

/// Détail fictif ; seuls le statut, le motif, le paiement et la disponibilité varient.
LandAcquisitionDetail detail({
  required String status,
  String? reason,
  bool withClosure = true,
  String availability = 'not_declared',
  bool blockedStep = false,
}) => LandAcquisitionDetail.fromJson({
  'id': _id,
  'reference': 'ACQ-FICTIF-1',
  'name': 'Terrain fictif',
  'region': 'Région fictive',
  'commune': 'Commune fictive',
  'destinationFarm': null,
  'status': status,
  'operationalAvailability': availability,
  'announcedSurfaceHa': null,
  'measuredSurfaceHa': null,
  'progress': {
    'applicableSteps': 2,
    'doneSteps': 1,
    'blockedSteps': blockedStep ? 1 : 0,
    'waitingSteps': 0,
    'overdueSteps': 0,
    'percentDone': 50,
    'nextDueDate': null,
  },
  'announcedSurfaceSource': null,
  'measuredSurfaceSource': null,
  'availabilityDeclaration': {'declaredAt': null},
  'closure': withClosure ? {'reason': reason} : null,
  'steps': <Map<String, dynamic>>[],
  'followUps': <Map<String, dynamic>>[],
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

Future<void> pumpDetail(WidgetTester tester, LandAcquisitionDetail value) async {
  await initializeDateFormatting('fr');
  tester.view.physicalSize = const Size(1400, 2400);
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

void main() {
  group('texte de statut', () {
    test('dossier actif sans clôture', () {
      final text = acquisitionStatusNotice(detail(status: 'procedures', withClosure: false));
      expect(text, 'Dossier non clôturé (actif). $_activeSuffix');
    });

    test('dossier actif rouvert : le motif est un historique, jamais une clôture', () {
      for (final status in ['prospection', 'study', 'acquisition', 'procedures']) {
        final text = acquisitionStatusNotice(detail(status: status, reason: _reason));
        expect(text, contains('rouvert'), reason: status);
        expect(text, contains('à titre d’historique : $_reason'), reason: status);
        expect(text, isNot(contains('Dossier clôturé')), reason: status);
        expect(text, isNot(contains('clôturé explicitement')), reason: status);
      }
    });

    test('un motif vide ou blanc équivaut à aucun motif', () {
      expect(
        acquisitionStatusNotice(detail(status: 'study', reason: '   ')),
        acquisitionStatusNotice(detail(status: 'study', withClosure: false)),
      );
      expect(
        acquisitionStatusNotice(detail(status: 'closed', reason: '')),
        'Dossier clôturé. Aucun motif de clôture n’est disponible.',
      );
    });

    test('statuts terminaux : libellés distincts, avec ou sans motif', () {
      expect(
        acquisitionStatusNotice(detail(status: 'closed', reason: _reason)),
        'Dossier clôturé explicitement : $_reason',
      );
      expect(
        acquisitionStatusNotice(detail(status: 'closed', withClosure: false)),
        'Dossier clôturé. Aucun motif de clôture n’est disponible.',
      );
      expect(
        acquisitionStatusNotice(detail(status: 'suspended', reason: _reason)),
        'Dossier suspendu. Motif enregistré : $_reason',
      );
      expect(
        acquisitionStatusNotice(detail(status: 'suspended', withClosure: false)),
        'Dossier suspendu. Aucun motif n’est disponible.',
      );
      expect(
        acquisitionStatusNotice(detail(status: 'abandoned', reason: _reason)),
        'Dossier abandonné. Motif enregistré : $_reason',
      );
      expect(
        acquisitionStatusNotice(detail(status: 'abandoned', withClosure: false)),
        'Dossier abandonné. Aucun motif n’est disponible.',
      );
    });

    test('suspendu et abandonné ne sont jamais présentés comme clôturés', () {
      for (final status in ['suspended', 'abandoned']) {
        for (final reason in [_reason, null]) {
          final text = acquisitionStatusNotice(detail(status: status, reason: reason));
          expect(text, isNot(contains('clôtur')), reason: '$status / $reason');
        }
      }
    });

    test('la disponibilité et les démarches ne changent pas le statut annoncé', () {
      final base = acquisitionStatusNotice(detail(status: 'procedures', withClosure: false));
      expect(
        acquisitionStatusNotice(detail(status: 'procedures', withClosure: false, availability: 'available')),
        base,
      );
      expect(acquisitionStatusNotice(detail(status: 'procedures', withClosure: false, blockedStep: true)), base);
      expect(
        acquisitionStatusNotice(detail(status: 'closed', reason: _reason, availability: 'unavailable')),
        'Dossier clôturé explicitement : $_reason',
      );
    });
  });

  group('fiche du dossier', () {
    testWidgets('dossier actif sans clôture', (tester) async {
      await pumpDetail(tester, detail(status: 'procedures', withClosure: false));
      expect(find.text('Dossier non clôturé (actif). $_activeSuffix'), findsOneWidget);
      expect(find.text('Démarches administratives'), findsOneWidget);
      expect(find.textContaining('Dossier clôturé'), findsNothing);
    });

    testWidgets('dossier rouvert avec motif conservé : pas de « Dossier clôturé »', (tester) async {
      await pumpDetail(tester, detail(status: 'study', reason: _reason));
      expect(find.textContaining('rouvert'), findsOneWidget);
      expect(find.textContaining('à titre d’historique : $_reason'), findsOneWidget);
      expect(find.textContaining('Dossier clôturé'), findsNothing);
      expect(find.text('Étude'), findsOneWidget);
      expect(find.text('Clôturé'), findsNothing);
    });

    testWidgets('dossier clôturé avec motif', (tester) async {
      await pumpDetail(tester, detail(status: 'closed', reason: _reason));
      expect(find.text('Dossier clôturé explicitement : $_reason'), findsOneWidget);
      expect(find.text('Clôturé'), findsOneWidget);
      expect(find.textContaining('rouvert'), findsNothing);
    });

    testWidgets('dossier clôturé sans motif disponible', (tester) async {
      await pumpDetail(tester, detail(status: 'closed', withClosure: false));
      expect(find.text('Dossier clôturé. Aucun motif de clôture n’est disponible.'), findsOneWidget);
      expect(find.textContaining('non clôturé'), findsNothing);
    });

    testWidgets('dossier suspendu avec motif', (tester) async {
      await pumpDetail(tester, detail(status: 'suspended', reason: _reason));
      expect(find.text('Dossier suspendu. Motif enregistré : $_reason'), findsOneWidget);
      expect(find.text('Suspendu'), findsOneWidget);
      expect(find.textContaining('clôtur'), findsNothing);
    });

    testWidgets('dossier suspendu sans motif disponible', (tester) async {
      await pumpDetail(tester, detail(status: 'suspended', withClosure: false));
      expect(find.text('Dossier suspendu. Aucun motif n’est disponible.'), findsOneWidget);
      expect(find.textContaining('clôtur'), findsNothing);
    });

    testWidgets('dossier abandonné avec motif', (tester) async {
      await pumpDetail(tester, detail(status: 'abandoned', reason: _reason));
      expect(find.text('Dossier abandonné. Motif enregistré : $_reason'), findsOneWidget);
      expect(find.text('Abandonné'), findsOneWidget);
      expect(find.textContaining('clôtur'), findsNothing);
    });

    testWidgets('dossier abandonné sans motif disponible', (tester) async {
      await pumpDetail(tester, detail(status: 'abandoned', withClosure: false));
      expect(find.text('Dossier abandonné. Aucun motif n’est disponible.'), findsOneWidget);
      expect(find.textContaining('clôtur'), findsNothing);
    });
  });
}
