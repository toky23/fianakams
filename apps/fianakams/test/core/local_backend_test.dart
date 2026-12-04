import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/local_acquisitions.dart';
import 'package:fianakams/core/local/local_weather.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/land_acquisitions/domain/land_acquisition.dart';
import 'package:fianakams/features/weather/domain/weather.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';

String org(String path) => '/v1/organizations/$orgA$path';

List<String> farmNames(String userId) =>
    FarmDirectory.fromJson(backendFor(userId).get(org('/farms'))).farms.map((f) => f.farm.name).toList();

WeatherReport weather(String farmId, {String? landId, String userId = '', bool failure = false}) =>
    WeatherReport.fromJson(
      backendFor(
        userId.isEmpty ? adminA : userId,
        weatherFailure: failure,
      ).get(org('/farms/$farmId/weather'), query: {'landId': ?landId}),
    );

void main() {
  group('accès par ferme', () {
    test('chaque profil ne voit que ses fermes actives', () {
      expect(farmNames(adminA), ['Ferme Côte Est (démo)', 'Ferme Hautes Terres (démo)', 'Ferme Sud-Ouest (démo)']);
      expect(farmNames(managerHtCe), ['Ferme Côte Est (démo)', 'Ferme Hautes Terres (démo)']);
      expect(farmNames(employeeHt), ['Ferme Hautes Terres (démo)'], reason: 'affectation Côte Est révoquée');
      expect(farmNames(employeeCe), ['Ferme Côte Est (démo)']);
    });

    test('la consolidation n’est proposée qu’avec la permission dédiée', () {
      bool consolidate(String userId) => FarmDirectory.fromJson(backendFor(userId).get(org('/farms'))).canConsolidate;
      expect(consolidate(adminA), isTrue);
      expect(consolidate(managerHtCe), isTrue);
      expect(consolidate(employeeHt), isFalse);
      expect(() => backendFor(employeeHt).get(org('/consolidated/overview')), throwsA(isA<PermissionFailure>()));
    });

    test('404 uniforme hors affectation, autre entreprise ou identifiant inconnu', () {
      expect(() => backendFor(employeeHt).get(org('/farms/$farmCe/tasks')), throwsA(isA<NotFoundFailure>()));
      expect(() => backendFor(adminA).get(org('/farms/$farmB/tasks')), throwsA(isA<NotFoundFailure>()));
      expect(() => backendFor(adminA).get('/v1/organizations/$orgB/farms'), throwsA(isA<NotFoundFailure>()));
      expect(() => backendFor(adminA).get(org('/farms/pas-un-uuid/tasks')), throwsA(isA<ValidationFailure>()));
    });

    test('les données suivent la ferme demandée', () {
      final titles = items(backendFor(employeeHt).get(org('/farms/$farmHt/tasks'))).map((t) => t['title']);
      expect(titles, containsAll(['Ramasser les œufs', 'Désherber la parcelle Nord']));
      expect(titles, isNot(contains('Peser les porcs')));
    });

    test('les notifications d’une ferme révoquée disparaissent', () {
      final titles = items(backendFor(employeeHt).get(org('/notifications'))).map((n) => n['title']);
      expect(titles, ['Nouvelle tâche : Ramasser les œufs']);
    });

    test('les affectations sont réservées aux responsables (403 dans une ferme accessible)', () {
      expect(() => backendFor(employeeHt).get(org('/farms/$farmHt/members')), throwsA(isA<PermissionFailure>()));
      final members = items(backendFor(managerHtCe).get(org('/farms/$farmHt/members'))).map(FarmMember.fromJson);
      expect(members.map((m) => m.displayName), containsAll(['Employé Hautes Terres démo', 'Membre familial démo']));
    });
  });

  group('surfaces exactes', () {
    test('terrain, parcelles et reste sont calculés sans flottant', () {
      final lands = items(backendFor(adminA).get(org('/farms/$farmHt/lands'))).map(Land.fromJson);
      final big = lands.firstWhere((l) => l.name == 'Grand terrain (exemple)');
      expect((big.surfaceHa, big.plotsSurfaceHa, big.remainingSurfaceHa, big.plotCount), ('12.5', '10.25', '2.25', 2));
    });

    test('la vue consolidée additionne chaque ferme une fois', () {
      final overview = ConsolidatedOverview.fromJson(backendFor(adminA).get(org('/consolidated/overview')));
      expect(overview.includedFarms, hasLength(3));
      expect(overview.landSurfaceHa, '26.55');
      expect(overview.plotSurfaceHa, '19.6');
      expect((overview.chickens, overview.pigs), (175, 8));
      final manager = ConsolidatedOverview.fromJson(backendFor(managerHtCe).get(org('/consolidated/overview')));
      expect(manager.landSurfaceHa, '23.55', reason: 'Sud-Ouest non accessible au responsable');
    });
  });

  group('météo', () {
    test('Hautes Terres : démonstration à jour avec suggestions à examiner', () {
      final report = weather(farmHt);
      expect(report.stateAt(fixedNow), WeatherDisplayState.demo);
      expect(report.snapshot!.providerName, contains('fictives'));
      final suggestions = report.suggestionsAt(fixedNow);
      expect(suggestions.map((s) => s.activity), [Activity.crops, Activity.poultry]);
      expect(suggestions.first.startDate, '2026-11-03');
      expect(suggestions.first.relatedTaskIds, [demoId('802')]);
      expect(suggestions.last.explanation, contains('intérieur du poulailler'));
      expect(suggestions.every((s) => s.explanation.contains('aucune tâche n’est déplacée')), isTrue);
    });

    test('une copie périmée ne produit aucune suggestion', () {
      final report = weather(farmCe);
      expect(report.stateAt(fixedNow), WeatherDisplayState.stale);
      expect(report.suggestions, isEmpty);
    });

    test('un terrain éloigné utilise ses propres coordonnées', () {
      final report = weather(farmCe, landId: landCeRemote);
      expect(report.locationFromLand, isTrue);
      expect(report.location!.latitude, '-18.0600');
      expect(report.stateAt(fixedNow), WeatherDisplayState.demo);
    });

    test('sans coordonnées, ou en panne, l’état est explicite', () {
      expect(weather(farmSo).stateAt(fixedNow), WeatherDisplayState.absent);
      expect(weather(farmHt, failure: true).stateAt(fixedNow), WeatherDisplayState.error);
    });

    test('la fraîcheur est réévaluée à l’affichage', () {
      final report = weather(farmHt);
      final later = fixedNow.add(const Duration(hours: 3));
      expect(report.stateAt(later), WeatherDisplayState.stale);
      expect(report.suggestionsAt(later), isEmpty);
    });

    test('déduplication par ferme, règle et fenêtre, puis intervalle minimal', () {
      final entry = testFixtures.list('weatherDemo').first;
      final snapshot = materializeDemoSnapshot(
        entry,
        latitude: '-18.77',
        longitude: '47.53',
        timezone: 'Indian/Antananarivo',
        now: fixedNow,
      );
      final rules = testFixtures.list('weatherRules').where((r) => r['farmId'] == farmHt).toList();
      final first = evaluateWeatherRules(
        farmId: farmHt,
        rules: rules,
        snapshot: snapshot,
        tasks: const [],
        now: fixedNow,
      );
      expect(first, hasLength(2));
      final again = evaluateWeatherRules(
        farmId: farmHt,
        rules: rules,
        snapshot: snapshot,
        tasks: const [],
        now: fixedNow,
        recent: [for (final s in first) (id: s['id'] as String, ruleId: s['ruleId'] as String, createdAt: fixedNow)],
      );
      expect(again, isEmpty);
      expect(first.every((s) => s['status'] == 'pending_review'), isTrue);
    });
  });

  group('acquisitions foncières', () {
    List<LandAcquisitionSummary> list(String userId, [Map<String, String> query = const {}]) => items(
      backendFor(userId).get(org('/land-acquisitions'), query: query),
    ).map(LandAcquisitionSummary.fromJson).toList();

    AcquisitionFinancialSummary finances(String id) => AcquisitionFinancialSummary.fromJson(
      backendFor(adminA).get(org('/land-acquisitions/${demoId(id)}/financial-summary')),
    );

    test('visibilité selon les droits fonciers et la ferme de destination', () {
      expect(list(adminA).map((a) => a.reference), ['ACQ-2025-004', 'ACQ-2026-001', 'ACQ-2026-007']);
      expect(list(managerHtCe).map((a) => a.reference), ['ACQ-2025-004', 'ACQ-2026-001']);
      expect(list(memberA).map((a) => a.reference), ['ACQ-2026-001', 'ACQ-2026-007']);
      expect(list(employeeHt), isEmpty);
      expect(
        () => backendFor(memberA).get(org('/land-acquisitions/${demoId('1502')}')),
        throwsA(isA<NotFoundFailure>()),
      );
    });

    test('filtres destination absente et échéance', () {
      expect(list(adminA, {'destination': 'none'}).map((a) => a.reference), ['ACQ-2026-007']);
      expect(list(adminA, {'dueBefore': '2026-10-01'}).map((a) => a.reference), ['ACQ-2025-004']);
      expect(() => list(adminA, {'destination': 'ailleurs'}), throwsA(isA<ValidationFailure>()));
    });

    test('filtre par responsable : seulement parmi les dossiers visibles, combinable avec les autres filtres', () {
      List<String> refs(String userId, Map<String, String> query) =>
          list(userId, query).map((a) => a.reference).toList();

      expect(refs(adminA, {'responsibleUserId': adminA}), ['ACQ-2026-001', 'ACQ-2026-007']);
      expect(refs(adminA, {'responsibleUserId': managerHtCe}), ['ACQ-2025-004']);
      expect(list(adminA, {'responsibleUserId': adminA}).every((a) => a.responsibleUserId == adminA), isTrue);
      expect(refs(adminA, {'responsibleUserId': adminA, 'destination': 'none'}), ['ACQ-2026-007']);
      expect(refs(adminA, {'responsibleUserId': adminA, 'status': 'study'}), ['ACQ-2026-007']);
      expect(refs(adminA, {'responsibleUserId': adminA, 'status': 'procedures'}), isEmpty);
      expect(refs(adminA, {'responsibleUserId': adminA, 'dueBefore': '2026-10-01'}), isEmpty);
      expect(refs(adminA, {'responsibleUserId': managerHtCe, 'dueBefore': '2026-10-01'}), ['ACQ-2025-004']);
      expect(refs(adminA, {'responsibleUserId': managerHtCe, 'destination': 'none'}), isEmpty);
    });

    test('filtre par responsable : ni dossier invisible, ni droit élargi, ni fuite d’existence', () {
      // ACQ-2026-007 (portée entreprise, responsable : l'administratrice) reste invisible du responsable de fermes.
      expect(list(managerHtCe, {'responsibleUserId': adminA}).map((a) => a.reference), ['ACQ-2026-001']);
      expect(list(managerHtCe, {'responsibleUserId': managerHtCe}).map((a) => a.reference), ['ACQ-2025-004']);
      // Sans droit foncier : toujours vide, quel que soit le responsable demandé.
      for (final responsible in [adminA, managerHtCe, employeeHt]) {
        expect(list(employeeHt, {'responsibleUserId': responsible}), isEmpty);
        expect(list(employeeCe, {'responsibleUserId': responsible}), isEmpty);
      }
      // Un responsable sans dossier visible donne une liste vide, pas une erreur.
      expect(list(memberA, {'responsibleUserId': memberA}), isEmpty);
      expect(list(memberA, {'responsibleUserId': demoId('999')}), isEmpty);
      // Sans filtre, la visibilité est inchangée.
      expect(list(managerHtCe).map((a) => a.reference), ['ACQ-2025-004', 'ACQ-2026-001']);
      expect(() => list(adminA, {'responsibleUserId': 'pas-un-uuid'}), throwsA(isA<ValidationFailure>()));
    });

    test('prix 1 000, acomptes 300 + 200, frais 80 : 500 restants, 580 payés, avance comptée une fois', () {
      final f = finances('1501');
      expect(f.agreedPriceMinor, 1000000);
      expect((f.seller.paidNetMinor, f.seller.remainingMinor), (500000, 500000));
      expect((f.feesValidatedMinor, f.feesPaidMinor), (80000, 80000));
      expect((f.totalPaidNetMinor, f.totalCommittedMinor), (580000, 1080000));
      expect((f.advancedMinor, f.reimbursedMinor, f.outstandingAdvanceMinor), (80000, 80000, 0));
    });

    test('payé intégralement ne signifie ni titré ni clôturé', () {
      final f = finances('1502');
      expect(f.seller.status, SellerPaymentStatus.paid);
      expect((f.agreedPriceMinor, f.agreementVersion, f.feesDraftMinor), (600000, 2, 30000));
      final detail = LandAcquisitionDetail.fromJson(
        backendFor(adminA).get(org('/land-acquisitions/${demoId('1502')}')),
      );
      expect(detail.summary.status, AcquisitionStatus.procedures);
      expect(detail.closureReason, isNull);
      expect(detail.summary.availability, OperationalAvailability.available);
      final boundary = detail.steps.firstWhere((s) => s.status == StepStatus.blocked);
      expect(boundary.blockedReason, contains('médiation'));
    });

    test('contacts et pièces sensibles masqués sans droit documentaire', () {
      final detail = LandAcquisitionDetail.fromJson(
        backendFor(managerHtCe).get(org('/land-acquisitions/${demoId('1501')}')),
      );
      expect(detail.parties.every((p) => p.contact == null), isTrue);
      expect(detail.documents.where((d) => d.restricted), isNotEmpty);
      expect(detail.documents.map((d) => d.title), isNot(contains('Promesse de vente (fictive)')));
    });

    test('synthèse refusée (403) sans droit financier, montants absents de la liste', () {
      final rights = AcquisitionRights.of(const ['acquisition.read']);
      expect(rights.financeRead, isFalse);
      final membership = testFixtures.list('memberships').firstWhere((m) => m['userId'] == managerHtCe);
      final saved = List.of(membership['permissions'] as List);
      addTearDown(() => membership['permissions'] = saved);
      membership['permissions'] = ['acquisition.read'];
      expect(
        () => backendFor(managerHtCe).get(org('/land-acquisitions/${demoId('1501')}/financial-summary')),
        throwsA(isA<PermissionFailure>()),
      );
      expect(list(managerHtCe).every((a) => a.sellerPayment == null), isTrue);
    });

    test('un trop-perçu est signalé explicitement', () {
      final summary = AcquisitionFinancialSummary.fromJson(
        summarizeAcquisitionFinances(
          agreements: [
            {'version': 1, 'agreedPriceMinor': 1000, 'supersededAt': '2026-02-01T00:00:00.000Z'},
            {'version': 2, 'agreedPriceMinor': 400, 'supersededAt': null},
          ],
          documents: [
            {
              'id': 'prix',
              'nature': 'land_purchase',
              'category': 'seller_price',
              'status': 'validated',
              'amountMinor': 400,
            },
          ],
          settlements: [
            {
              'id': 's1',
              'documentId': 'prix',
              'kind': 'payment',
              'amountMinor': 500,
              'paidBy': {'kind': 'cash_account'},
            },
          ],
          reimbursements: const [],
          budgets: const [],
        ),
      );
      expect(summary.seller.status, SellerPaymentStatus.overpaid);
      expect((summary.seller.overpaidMinor, summary.seller.remainingMinor), (100, 0));
    });
  });
}
