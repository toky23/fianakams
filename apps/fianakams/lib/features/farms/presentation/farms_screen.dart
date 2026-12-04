import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/domain/decimal.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/farm.dart';
import 'farm_providers.dart';
import 'farm_selector.dart';

String _ha(String value) => '${ExactDecimal.display(value)} ha';

/// Fermes accessibles, leurs terrains et leurs affectations.
class FarmsScreen extends ConsumerWidget {
  const FarmsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Fermes',
      subtitle: 'Entreprise › fermes › terrains › parcelles',
      body: AsyncValueView(
        value: ref.watch(myFarmsProvider),
        onRetry: () => retryFromOrganization(ref, myFarmsProvider),
        isEmpty: (directory) => directory.farms.isEmpty,
        empty: const EmptyView(
          title: 'Aucune ferme accessible',
          message: 'Aucune affectation active ne vous donne accès à une ferme.',
          icon: Icons.holiday_village_outlined,
        ),
        data: (directory) => PageListView(
          children: [
            PlannedFeatureCard(
              icon: Icons.info_outline,
              title: '${directory.farms.length} ferme(s) accessible(s)',
              message: directory.canConsolidate
                  ? 'Vous pouvez consulter la vue « Toutes les fermes » sur ces seules fermes.'
                  : 'Seules les fermes de vos affectations actives sont visibles ; aucune vue consolidée.',
            ),
            const SizedBox(height: FkSpacing.md),
            for (final farm in directory.farms) ...[_FarmCard(farm: farm), const SizedBox(height: FkSpacing.md)],
          ],
        ),
      ),
    );
  }
}

class _FarmCard extends ConsumerWidget {
  const _FarmCard({required this.farm});
  final MyFarm farm;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final f = farm.farm;
    return FkSectionCard(
      title: f.name,
      subtitle: '${f.region} · ${f.commune}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: FkSpacing.sm,
            runSpacing: FkSpacing.sm,
            children: [
              FkStatusBadge(label: farmAccessLabel(farm), tone: FkTone.success, icon: Icons.badge_outlined),
              if (f.siteType case final siteType?)
                FkStatusBadge(label: siteType.label, tone: FkTone.neutral, icon: Icons.domain_outlined),
              for (final activity in f.activities)
                FkStatusBadge(label: activity.label, tone: FkTone.neutral, icon: Icons.spa_outlined),
              FkStatusBadge(
                label: farm.financeAccess.label,
                tone: farm.financeAccess == FinanceAccess.none ? FkTone.neutral : FkTone.info,
                icon: Icons.account_balance_wallet_outlined,
              ),
            ],
          ),
          const SizedBox(height: FkSpacing.sm),
          Text(
            f.location == null
                ? 'Coordonnées non renseignées : météo indisponible pour ce site.'
                : 'Coordonnées ${f.location!.label}${f.location!.isExample ? ' (exemple)' : ''} · fuseau ${f.timezone}',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: FkSpacing.md),
          Text('Terrains', style: theme.textTheme.titleSmall),
          AsyncValueView(
            value: ref.watch(farmLandsProvider(f.id)),
            onRetry: () => ref.invalidate(farmLandsProvider(f.id)),
            isEmpty: (lands) => lands.isEmpty,
            empty: const EmptyView(title: 'Aucun terrain'),
            data: (lands) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final land in lands)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const FkIconBadge(icon: Icons.landscape_outlined, color: FkColors.earth, size: 32),
                    title: Text(land.name),
                    subtitle: Text(
                      '${_ha(land.surfaceHa)} · ${_ha(land.plotsSurfaceHa)} en ${land.plotCount} parcelle(s) · '
                      'reste ${_ha(land.remainingSurfaceHa)}'
                      '${land.location != null ? ' · coordonnées propres' : ''}',
                    ),
                  ),
                Text(
                  'Total : ${_ha(ExactDecimal.sumFormatted(lands.map((l) => l.surfaceHa)))}',
                  style: theme.textTheme.labelLarge,
                ),
              ],
            ),
          ),
          const SizedBox(height: FkSpacing.md),
          Text('Équipe affectée', style: theme.textTheme.titleSmall),
          if (!farm.isManager)
            Padding(
              padding: const EdgeInsets.only(top: FkSpacing.xs),
              child: Text('Visible par les responsables de cette ferme uniquement.', style: theme.textTheme.bodySmall),
            )
          else
            AsyncValueView(
              value: ref.watch(farmMembersProvider(f.id)),
              onRetry: () => ref.invalidate(farmMembersProvider(f.id)),
              isEmpty: (members) => members.isEmpty,
              empty: Padding(
                padding: const EdgeInsets.only(top: FkSpacing.xs),
                child: Text(
                  farm.viaOrganization
                      ? 'Aucune affectation propre : accès de l’entreprise uniquement.'
                      : 'Aucune affectation active.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
              data: (members) => Column(
                children: [
                  for (final m in members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        radius: 16,
                        backgroundColor: FkColors.forestSoft,
                        child: Icon(Icons.person_outline, size: 18, color: FkColors.forest),
                      ),
                      title: Text(m.displayName),
                      subtitle: Text('${m.farmRoles.map((r) => r.label).join(' · ')} · ${m.financeAccess.label}'),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
