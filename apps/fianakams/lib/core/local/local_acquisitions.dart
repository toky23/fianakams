import 'dart:math' as math;

typedef Json = Map<String, dynamic>;

/// Portage de `backend/src/modules/acquisitions` (droits, avancement, synthèse financière).

class AcquisitionRights {
  const AcquisitionRights({
    required this.read,
    required this.manage,
    required this.central,
    required this.financeRead,
    required this.documentsRead,
  });

  factory AcquisitionRights.of(List<String> permissions) => AcquisitionRights(
    read: permissions.contains('acquisition.read'),
    manage: permissions.contains('acquisition.manage'),
    central: permissions.contains('acquisition.central'),
    financeRead: permissions.contains('acquisition.finance.read'),
    documentsRead: permissions.contains('acquisition.documents.read'),
  );

  final bool read;
  final bool manage;
  final bool central;
  final bool financeRead;
  final bool documentsRead;
}

/// Portée entreprise : droit central explicite ; portée ferme : accès à la ferme de destination.
bool canSeeAcquisition(AcquisitionRights rights, Set<String> accessibleFarmIds, Json acquisition) {
  if (!rights.read) return false;
  if (acquisition['accessScope'] == 'organization') return rights.central;
  final destination = acquisition['destinationFarmId'] as String?;
  return destination != null && accessibleFarmIds.contains(destination);
}

const _openSteps = {'todo', 'in_progress', 'waiting_third_party', 'blocked'};

Json summarizeProgress(List<Json> steps, String today) {
  final applicable = steps.where((s) => s['status'] != 'not_applicable').toList();
  final done = applicable.where((s) => s['status'] == 'done').length;
  final open = applicable.where((s) => _openSteps.contains(s['status'])).toList();
  final dueDates = [
    for (final s in open)
      if (s['dueDate'] != null) s['dueDate'] as String,
  ]..sort();
  return {
    'applicableSteps': applicable.length,
    'doneSteps': done,
    'blockedSteps': open.where((s) => s['status'] == 'blocked').length,
    'waitingSteps': open.where((s) => s['status'] == 'waiting_third_party').length,
    'overdueSteps': dueDates.where((d) => d.compareTo(today) < 0).length,
    'percentDone': applicable.isEmpty ? 0 : (done * 100) ~/ applicable.length,
    'nextDueDate': dueDates.firstOrNull,
  };
}

/// Prix compté une fois (ses acomptes sont des règlements du même document), avance
/// remboursée sans second coût, brouillons et annulations hors engagements.
Json summarizeAcquisitionFinances({
  required List<Json> agreements,
  required List<Json> documents,
  required List<Json> settlements,
  required List<Json> reimbursements,
  required List<Json> budgets,
}) {
  final warnings = <String>[];
  final sorted = [...agreements]..sort((a, b) => (a['version'] as int) - (b['version'] as int));
  final current = sorted.where((a) => a['supersededAt'] == null).lastOrNull;

  final validated = documents.where((d) => d['status'] == 'validated').toList();
  int net(Set<Object?> ids) => settlements
      .where((s) => ids.contains(s['documentId']))
      .fold(0, (sum, s) => sum + (s['kind'] == 'payment' ? s['amountMinor'] as int : -(s['amountMinor'] as int)));
  int total(Iterable<Json> docs) => docs.fold(0, (sum, d) => sum + (d['amountMinor'] as int));

  final purchase = validated.where((d) => d['nature'] == 'land_purchase').toList();
  if (purchase.length > 1) warnings.add('Plusieurs documents de prix d’achat validés : vérifier le doublon.');
  final price = current?['agreedPriceMinor'] as int?;
  if (price != null && purchase.any((d) => d['amountMinor'] != price)) {
    warnings.add('Le document de prix ne correspond pas au prix convenu courant.');
  }
  final sellerPaid = net(purchase.map((d) => d['id']).toSet());
  final overpaid = price == null ? 0 : math.max(0, sellerPaid - price);
  final remaining = price == null ? 0 : math.max(0, price - sellerPaid);
  final sellerStatus = price == null
      ? 'no_agreement'
      : overpaid > 0
      ? 'overpaid'
      : sellerPaid == 0
      ? 'unpaid'
      : remaining == 0
      ? 'paid'
      : 'partial';

  final fees = validated.where((d) => d['nature'] == 'acquisition_fee').toList();
  final feesValidated = total(fees);
  final feesPaid = net(fees.map((d) => d['id']).toSet());
  final categories = {
    ...budgets.map((b) => b['category'] as String),
    ...fees.map((d) => d['category'] as String),
  }.toList()..sort();

  final validIds = validated.map((d) => d['id']).toSet();
  final advances = settlements
      .where((s) => validIds.contains(s['documentId']) && s['kind'] == 'payment')
      .where((s) => (s['paidBy'] as Json)['kind'] == 'member_advance')
      .toList();
  final advanceIds = advances.map((s) => s['id']).toSet();
  final advanced = advances.fold(0, (sum, s) => sum + (s['amountMinor'] as int));
  final reimbursed = reimbursements
      .where((r) => advanceIds.contains(r['settlementId']))
      .fold(0, (sum, r) => sum + (r['amountMinor'] as int));
  if (reimbursed > advanced) warnings.add('Remboursements d’avances supérieurs aux avances.');

  return {
    'agreedPriceMinor': price,
    'agreementVersion': current?['version'],
    'priceHistory': [
      for (final a in sorted)
        {'version': a['version'], 'agreedPriceMinor': a['agreedPriceMinor'], 'supersededAt': a['supersededAt']},
    ],
    'seller': {
      'paidNetMinor': sellerPaid,
      'remainingMinor': remaining,
      'overpaidMinor': overpaid,
      'status': sellerStatus,
    },
    'fees': {
      'validatedMinor': feesValidated,
      'paidNetMinor': feesPaid,
      'remainingMinor': math.max(0, feesValidated - feesPaid),
      'draftMinor': total(documents.where((d) => d['status'] == 'draft' && d['nature'] == 'acquisition_fee')),
      'byCategory': [
        for (final category in categories)
          () {
            final docs = fees.where((d) => d['category'] == category);
            final categoryBudgets = budgets.where((b) => b['category'] == category);
            return {
              'category': category,
              'budgetMinor': categoryBudgets.isEmpty
                  ? null
                  : categoryBudgets.fold(0, (sum, b) => sum + (b['budgetMinor'] as int)),
              'validatedMinor': total(docs),
              'paidMinor': net(docs.map((d) => d['id']).toSet()),
            };
          }(),
      ],
    },
    'budgetMinor': budgets.fold(0, (sum, b) => sum + (b['budgetMinor'] as int)),
    'totalCommittedMinor': (price ?? 0) + feesValidated,
    'totalPaidNetMinor': sellerPaid + feesPaid,
    'refundsReceivedMinor': settlements
        .where((s) => validIds.contains(s['documentId']) && s['kind'] == 'refund_received')
        .fold(0, (sum, s) => sum + (s['amountMinor'] as int)),
    'memberAdvances': {
      'advancedMinor': advanced,
      'reimbursedMinor': reimbursed,
      'outstandingMinor': math.max(0, advanced - reimbursed),
    },
    'sourceDocumentIds': [for (final d in documents) d['id']],
    'warnings': warnings,
  };
}
