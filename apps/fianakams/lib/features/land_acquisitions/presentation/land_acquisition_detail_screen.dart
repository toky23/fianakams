import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/routes.dart';
import '../../../app/theme.dart';
import '../../../core/domain/decimal.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/land_acquisitions_repository.dart';
import '../domain/land_acquisition.dart';
import 'acquisition_views.dart';

class LandAcquisitionDetailScreen extends ConsumerWidget {
  const LandAcquisitionDetailScreen({super.key, required this.acquisitionId});
  final String acquisitionId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = landAcquisitionProvider(acquisitionId);
    return PageScaffold(
      title: 'Dossier foncier',
      subtitle: 'Étapes, relances, interlocuteurs, pièces et coûts',
      leading: IconButton(
        tooltip: 'Retour aux dossiers',
        icon: const Icon(Icons.arrow_back),
        onPressed: () => context.go(AppRoutes.landAcquisitions),
      ),
      body: AsyncValueView(
        value: ref.watch(provider),
        onRetry: () => retryFromOrganization(ref, provider),
        data: (detail) => _DetailBody(detail: detail),
      ),
    );
  }
}

const _activeNoticeSuffix =
    'Démarches, paiement du vendeur et disponibilité sont suivis séparément : '
    'un vendeur intégralement payé ne signifie ni titre obtenu ni dossier clôturé.';

/// Message de statut de la fiche, déduit uniquement du statut actuel du dossier (`summary.status`).
///
/// `closureReason` peut être conservé après une réouverture : il ne prouve donc jamais, seul,
/// que le dossier est clôturé. Ni le paiement, ni les démarches, ni la disponibilité n'interviennent.
@visibleForTesting
String acquisitionStatusNotice(LandAcquisitionDetail detail) {
  final raw = detail.closureReason?.trim();
  final reason = (raw == null || raw.isEmpty) ? null : raw;
  return switch (detail.summary.status) {
    AcquisitionStatus.closed =>
      reason == null
          ? 'Dossier clôturé. Aucun motif de clôture n’est disponible.'
          : 'Dossier clôturé explicitement : $reason',
    AcquisitionStatus.suspended =>
      reason == null
          ? 'Dossier suspendu. Aucun motif n’est disponible.'
          : 'Dossier suspendu. Motif enregistré : $reason',
    AcquisitionStatus.abandoned =>
      reason == null
          ? 'Dossier abandonné. Aucun motif n’est disponible.'
          : 'Dossier abandonné. Motif enregistré : $reason',
    AcquisitionStatus.prospection ||
    AcquisitionStatus.study ||
    AcquisitionStatus.acquisition ||
    AcquisitionStatus.procedures =>
      reason == null
          ? 'Dossier non clôturé (actif). $_activeNoticeSuffix'
          : 'Dossier actif, rouvert. Motif d’une clôture antérieure conservé à titre d’historique : $reason. '
                '$_activeNoticeSuffix',
  };
}

class _DetailBody extends ConsumerWidget {
  const _DetailBody({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summary = detail.summary;
    final finances = detail.financeRead ? ref.watch(acquisitionFinancesProvider(summary.id)) : null;
    final sections = [
      _StepsSection(detail: detail),
      _FinanceSection(detail: detail),
      _FollowUpsSection(detail: detail),
      _PartiesSection(detail: detail),
      _DocumentsSection(detail: detail),
    ];
    return PageListView(
      children: [
        _HeaderCard(detail: detail),
        const SizedBox(height: FkSpacing.md),
        AcquisitionAxes(summary: summary, seller: finances?.value?.seller, sellerError: finances?.hasError ?? false),
        const SizedBox(height: FkSpacing.sm + 4),
        AcquisitionNotice(icon: Icons.call_split, text: acquisitionStatusNotice(detail)),
        const SizedBox(height: FkSpacing.md),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth < twoColumnMinContentWidth) {
              return Column(
                children: [
                  for (final s in sections) ...[s, const SizedBox(height: FkSpacing.md)],
                ],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: Column(
                    children: [
                      sections[0],
                      const SizedBox(height: FkSpacing.md),
                      sections[2],
                    ],
                  ),
                ),
                const SizedBox(width: FkSpacing.md),
                Expanded(
                  flex: 4,
                  child: Column(
                    children: [
                      sections[1],
                      const SizedBox(height: FkSpacing.md),
                      sections[3],
                      const SizedBox(height: FkSpacing.md),
                      sections[4],
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class _HeaderCard extends ConsumerWidget {
  const _HeaderCard({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final s = detail.summary;
    final timezone = ref.watch(currentOrganizationProvider).value?.organization.timezone ?? 'UTC';
    String surface(String? value, String? source) =>
        value == null ? 'non renseignée' : '${ExactDecimal.display(value)} ha${source != null ? ' ($source)' : ''}';
    return FkCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(s.name, style: theme.textTheme.titleLarge),
          Text('${s.reference} · ${s.region} · ${s.commune}', style: theme.textTheme.bodySmall),
          const SizedBox(height: FkSpacing.sm),
          Wrap(
            spacing: FkSpacing.sm,
            runSpacing: FkSpacing.xs,
            children: [
              FkStatusBadge(label: s.status.label, tone: acquisitionStatusTone(s.status)),
              FkStatusBadge(
                label: s.destinationFarmName ?? 'Ferme de destination non définie',
                tone: s.destinationFarmId == null ? FkTone.warning : FkTone.neutral,
                icon: Icons.location_on_outlined,
              ),
              FkStatusBadge(label: s.availability.label, tone: availabilityTone(s.availability)),
              const FkStatusBadge(label: 'Dossier fictif', tone: FkTone.info, icon: Icons.science_outlined),
            ],
          ),
          const SizedBox(height: FkSpacing.sm),
          Text('Surface annoncée : ${surface(s.announcedSurfaceHa, detail.announcedSurfaceSource)}'),
          Text('Surface mesurée : ${surface(s.measuredSurfaceHa, detail.measuredSurfaceSource)}'),
          if (detail.availabilityDeclaredAt != null)
            Text(
              'Disponibilité déclarée le ${formatInstantIn(timezone, detail.availabilityDeclaredAt!)}',
              style: theme.textTheme.bodySmall,
            ),
        ],
      ),
    );
  }
}

class _StepsSection extends StatelessWidget {
  const _StepsSection({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FkSectionCard(
      title: 'Étapes',
      subtitle: 'Modèle configurable de la famille (non légal)',
      child: Column(
        children: [
          for (final step in detail.steps)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: FkSpacing.sm),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: stepTone(step.status).color.withValues(alpha: 0.12),
                    child: Text('${step.order}', style: theme.textTheme.labelMedium),
                  ),
                  const SizedBox(width: FkSpacing.sm + 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(step.label, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        FkStatusBadge(label: step.status.label, tone: stepTone(step.status)),
                        if (step.actualDate != null)
                          Text('Réalisée le ${formatLocalDate(step.actualDate!)}', style: theme.textTheme.bodySmall)
                        else if (step.dueDate != null)
                          Text('Échéance ${formatLocalDate(step.dueDate!)}', style: theme.textTheme.bodySmall),
                        if (step.blockedReason != null)
                          Text(
                            'Blocage : ${step.blockedReason}',
                            style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                          ),
                        if (detail.documents.where((d) => d.stepId == step.id).length case final n when n > 0)
                          Text('$n pièce(s) liée(s)', style: theme.textTheme.bodySmall),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _FinanceSection extends ConsumerWidget {
  const _FinanceSection({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!detail.financeRead) {
      return const FkSectionCard(
        title: 'Synthèse financière',
        child: LockedSection(message: 'Montants réservés aux personnes ayant le droit de lecture financière foncière.'),
      );
    }
    final money = moneyFormatter(ref);
    final provider = acquisitionFinancesProvider(detail.summary.id);
    return FkSectionCard(
      title: 'Synthèse financière',
      subtitle: 'Calculée depuis les documents et règlements financiers',
      child: AsyncValueView(
        value: ref.watch(provider),
        onRetry: () => ref.invalidate(provider),
        data: (f) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            AmountRow(
              'Prix convenu',
              f.agreedPriceMinor == null ? 'Aucun accord' : money(f.agreedPriceMinor!),
              hint: f.agreementVersion != null && f.agreementVersion! > 1
                  ? 'Version ${f.agreementVersion} (prix révisé, historique conservé)'
                  : null,
            ),
            AmountRow('Payé au vendeur', money(f.seller.paidNetMinor)),
            AmountRow('Reste au vendeur', money(f.seller.remainingMinor), emphasis: true),
            if (f.seller.overpaidMinor > 0) AmountRow('Trop-perçu à traiter', money(f.seller.overpaidMinor)),
            const Divider(),
            AmountRow('Frais validés', money(f.feesValidatedMinor)),
            AmountRow('Frais payés', money(f.feesPaidMinor)),
            AmountRow('Frais restant à payer', money(f.feesRemainingMinor)),
            if (f.feesDraftMinor > 0)
              AmountRow('Estimations en brouillon', money(f.feesDraftMinor), hint: 'Hors engagement et hors coût'),
            for (final line in f.byCategory)
              AmountRow(
                '· ${feeCategoryLabels[line.category] ?? line.category}',
                '${money(line.paidMinor)} / ${money(line.validatedMinor)}',
                hint: line.budgetMinor != null ? 'Budget ${money(line.budgetMinor!)}' : null,
              ),
            const Divider(),
            AmountRow('Budget indicatif', money(f.budgetMinor)),
            AmountRow(
              'Coût total engagé',
              money(f.totalCommittedMinor),
              emphasis: true,
              hint: 'Prix convenu + frais validés',
            ),
            AmountRow('Total payé net', money(f.totalPaidNetMinor), emphasis: true),
            if (f.refundsReceivedMinor > 0) AmountRow('Remboursements reçus', money(f.refundsReceivedMinor)),
            if (f.advancedMinor > 0) ...[
              const Divider(),
              AmountRow(
                'Avances familiales',
                money(f.advancedMinor),
                hint: 'Remboursées ${money(f.reimbursedMinor)} · restant dû ${money(f.outstandingAdvanceMinor)}',
              ),
            ],
            const SizedBox(height: FkSpacing.sm),
            const AcquisitionNotice(
              icon: Icons.functions,
              text:
                  'Le prix et ses acomptes ne sont comptés qu’une fois ; une avance familiale remboursée '
                  'n’ajoute aucun coût. Aucun paiement n’est exécuté depuis l’application.',
            ),
            for (final warning in f.warnings)
              Padding(
                padding: const EdgeInsets.only(top: FkSpacing.sm),
                child: FkStatusBadge(label: warning, tone: FkTone.danger),
              ),
          ],
        ),
      ),
    );
  }
}

class _FollowUpsSection extends StatelessWidget {
  const _FollowUpsSection({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final steps = {for (final s in detail.steps) s.id: s.label};
    return FkSectionCard(
      title: 'Relances',
      subtitle: 'Les plus récentes d’abord',
      child: detail.followUps.isEmpty
          ? const EmptyView(title: 'Aucune relance')
          : Column(
              children: [
                for (final f in detail.followUps)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const FkIconBadge(icon: Icons.phone_callback_outlined, color: FkColors.info, size: 32),
                    title: Text(f.action),
                    subtitle: Text(
                      [
                        formatLocalDate(f.date),
                        ?steps[f.stepId],
                        if (f.nextFollowUpDate != null) 'prochaine relance ${formatLocalDate(f.nextFollowUpDate!)}',
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
    );
  }
}

class _PartiesSection extends StatelessWidget {
  const _PartiesSection({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context) {
    return FkSectionCard(
      title: 'Interlocuteurs',
      subtitle: detail.documentsRead ? 'Coordonnées fictives' : 'Coordonnées protégées',
      child: Column(
        children: [
          for (final p in detail.parties)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const FkIconBadge(icon: Icons.person_outline, color: FkColors.teal, size: 32),
              title: Text(p.displayName),
              subtitle: Text(
                '${partyRoleLabels[p.role] ?? p.role} · ${p.contact ?? 'coordonnées réservées au droit documentaire'}',
              ),
            ),
        ],
      ),
    );
  }
}

class _DocumentsSection extends StatelessWidget {
  const _DocumentsSection({required this.detail});
  final LandAcquisitionDetail detail;

  @override
  Widget build(BuildContext context) {
    return FkSectionCard(
      title: 'Pièces',
      subtitle: 'Références seulement : aucun fichier réel dans la démonstration',
      child: detail.documents.isEmpty
          ? const EmptyView(title: 'Aucune pièce')
          : Column(
              children: [
                for (final d in detail.documents)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: FkIconBadge(
                      icon: d.restricted ? Icons.lock_outline : Icons.description_outlined,
                      color: d.restricted ? FkColors.neutral : FkColors.forest,
                      size: 32,
                    ),
                    title: Text(d.title ?? 'Pièce protégée'),
                    subtitle: Text(
                      d.restricted
                          ? '${documentRoleLabels[d.role] ?? d.role} · accès documentaire requis'
                          : documentRoleLabels[d.role] ?? d.role,
                    ),
                  ),
              ],
            ),
    );
  }
}
