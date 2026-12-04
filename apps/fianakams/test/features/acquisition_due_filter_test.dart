import 'package:fianakams/features/land_acquisitions/domain/land_acquisition.dart';
import 'package:flutter_test/flutter_test.dart';

LandAcquisitionSummary summary(String reference, {int overdueSteps = 0, String? nextDueDate}) =>
    LandAcquisitionSummary.fromJson({
      'id': 'id-$reference',
      'reference': reference,
      'name': 'Dossier $reference',
      'region': 'Région',
      'commune': 'Commune',
      'destinationFarm': null,
      'status': 'procedures',
      'operationalAvailability': 'not_declared',
      'announcedSurfaceHa': null,
      'measuredSurfaceHa': null,
      'progress': {
        'applicableSteps': 3,
        'doneSteps': 1,
        'blockedSteps': 0,
        'waitingSteps': 0,
        'overdueSteps': overdueSteps,
        'percentDone': 33,
        'nextDueDate': nextDueDate,
      },
      'sellerPayment': null,
    });

void main() {
  group('filtre d’échéance des acquisitions', () {
    final late = summary('LATE', overdueSteps: 1, nextDueDate: '2026-10-31');
    final upcoming = summary('UPCOMING', nextDueDate: '2026-12-15');
    final none = summary('NONE');
    final all = [late, upcoming, none];

    List<String> refs(AcquisitionDueFilter? filter) => [
      for (final item in AcquisitionDueFilter.apply(all, filter)) item.reference,
    ];

    test('sans filtre, tous les dossiers restent visibles', () {
      expect(refs(null), ['LATE', 'UPCOMING', 'NONE']);
    });

    test('en retard : au moins une étape ouverte échue', () {
      expect(refs(AcquisitionDueFilter.overdue), ['LATE']);
    });

    test('avec échéance : une date d’échéance à venir ou échue, retard inclus', () {
      expect(refs(AcquisitionDueFilter.withDueDate), ['LATE', 'UPCOMING']);
    });

    test('sans échéance : aucune date sur les étapes ouvertes', () {
      expect(refs(AcquisitionDueFilter.withoutDueDate), ['NONE']);
    });

    test('« avec » et « sans » échéance sont complémentaires', () {
      final withDue = refs(AcquisitionDueFilter.withDueDate);
      final without = refs(AcquisitionDueFilter.withoutDueDate);
      expect([...withDue, ...without]..sort(), ['LATE', 'NONE', 'UPCOMING']);
    });

    test('les libellés correspondent aux trois catégories attendues', () {
      expect(AcquisitionDueFilter.values.map((f) => f.label), ['En retard', 'Avec échéance', 'Sans échéance']);
    });
  });
}
