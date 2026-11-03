import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/stat_card.dart';
import '../../../core/ui/status_badge.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/land_acquisition.dart';

const acquisitionDisclaimer =
    'Suivi interne du processus familial : il ne certifie ni une procédure légale, ni la validité '
    'd’un titre, et n’exécute aucun paiement ni aucune démarche externe.';

FkTone acquisitionStatusTone(AcquisitionStatus status) => switch (status) {
  AcquisitionStatus.closed => FkTone.success,
  AcquisitionStatus.suspended || AcquisitionStatus.abandoned => FkTone.neutral,
  AcquisitionStatus.procedures || AcquisitionStatus.acquisition => FkTone.info,
  _ => FkTone.warning,
};

FkTone stepTone(StepStatus status) => switch (status) {
  StepStatus.done => FkTone.success,
  StepStatus.blocked => FkTone.danger,
  StepStatus.waitingThirdParty => FkTone.warning,
  StepStatus.inProgress => FkTone.info,
  StepStatus.todo || StepStatus.notApplicable => FkTone.neutral,
};

FkTone sellerTone(SellerPaymentStatus status) => switch (status) {
  SellerPaymentStatus.paid => FkTone.success,
  SellerPaymentStatus.partial => FkTone.info,
  SellerPaymentStatus.overpaid => FkTone.danger,
  SellerPaymentStatus.unpaid || SellerPaymentStatus.noAgreement => FkTone.neutral,
};

FkTone availabilityTone(OperationalAvailability availability) => switch (availability) {
  OperationalAvailability.available => FkTone.success,
  OperationalAvailability.unavailable => FkTone.warning,
  OperationalAvailability.notDeclared => FkTone.neutral,
};

/// Formateur de montants dans la devise de l'entreprise active.
String Function(int minor) moneyFormatter(WidgetRef ref) {
  final organization = ref.watch(currentOrganizationProvider).value?.organization;
  return (minor) =>
      formatMoney(minor, currencyCode: organization?.currencyCode ?? '', decimals: organization?.currencyDecimals ?? 0);
}

/// Trois axes indépendants : démarches, paiement du vendeur et disponibilité.
class AcquisitionAxes extends ConsumerWidget {
  const AcquisitionAxes({super.key, required this.summary, required this.seller, this.sellerError = false});

  final LandAcquisitionSummary summary;

  /// `null` sans droit financier (ou pendant le chargement de la synthèse).
  final SellerPayment? seller;
  final bool sellerError;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = moneyFormatter(ref);
    final p = summary.progress;
    final procedureCaption = [
      '${p.doneSteps}/${p.applicableSteps} étapes terminées',
      if (p.blockedSteps > 0) '${p.blockedSteps} bloquée(s)',
      if (p.overdueSteps > 0) '${p.overdueSteps} en retard',
      if (p.nextDueDate != null) 'échéance ${formatLocalDate(p.nextDueDate!)}',
    ].join(' · ');
    return FkStatGrid(
      minTileWidth: 220,
      children: [
        FkStatCard(
          icon: Icons.fact_check_outlined,
          color: p.blockedSteps > 0 ? FkColors.danger : FkColors.forest,
          label: 'Démarches',
          value: '${p.percentDone} %',
          progress: p.percentDone / 100,
          caption: procedureCaption,
        ),
        FkStatCard(
          icon: Icons.handshake_outlined,
          color: FkColors.earth,
          label: 'Paiement du vendeur',
          value: seller == null ? (sellerError ? null : 'Accès financier requis') : seller!.status.label,
          unavailable: seller == null && !sellerError,
          hasError: sellerError,
          caption: seller == null
              ? 'Montants masqués sans droit de lecture financière'
              : seller!.overpaidMinor > 0
              ? 'Trop-perçu ${money(seller!.overpaidMinor)}'
              : 'Reste au vendeur ${money(seller!.remainingMinor)} · payé ${money(seller!.paidNetMinor)}',
        ),
        FkStatCard(
          icon: Icons.agriculture_outlined,
          color: FkColors.teal,
          label: 'Disponibilité',
          value: summary.availability.label,
          caption: 'Déclarée par un responsable, indépendante du paiement et du titre',
        ),
      ],
    );
  }
}

class AcquisitionNotice extends StatelessWidget {
  const AcquisitionNotice({super.key, this.text = acquisitionDisclaimer, this.icon = Icons.gavel_outlined});
  final String text;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(FkSpacing.sm + 4),
      decoration: BoxDecoration(
        color: FkColors.info.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(FkRadius.control),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: FkColors.info),
          const SizedBox(width: FkSpacing.sm),
          Expanded(
            child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: FkColors.text)),
          ),
        ],
      ),
    );
  }
}

/// Ligne libellé / valeur des synthèses.
class AmountRow extends StatelessWidget {
  const AmountRow(this.label, this.value, {super.key, this.emphasis = false, this.hint});
  final String label;
  final String value;
  final bool emphasis;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = emphasis ? theme.textTheme.titleSmall : theme.textTheme.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: style),
                if (hint != null) Text(hint!, style: theme.textTheme.bodySmall),
              ],
            ),
          ),
          const SizedBox(width: FkSpacing.sm),
          Text(value, style: style, textAlign: TextAlign.right),
        ],
      ),
    );
  }
}

class LockedSection extends StatelessWidget {
  const LockedSection({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const FkIconBadge(icon: Icons.lock_outline, color: FkColors.neutral, size: 32),
        const SizedBox(width: FkSpacing.sm + 4),
        Expanded(child: Text(message, style: Theme.of(context).textTheme.bodyMedium)),
      ],
    );
  }
}
