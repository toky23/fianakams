import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/domain/decimal.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../crops/presentation/crops_providers.dart';
import '../../crops/presentation/plot_cycles_dialog.dart';
import '../../farms/domain/farm.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../livestock/domain/animal_batch.dart';
import '../../livestock/presentation/livestock_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../../tasks/presentation/task_report_drafts_providers.dart';

String hectares(String value) => '${ExactDecimal.display(value)} ha';

/// Terrains, parcelles et lots d'animaux de la ferme choisie.
class OperationsScreen extends StatelessWidget {
  const OperationsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const DefaultTabController(
      length: 3,
      child: PageScaffold(
        title: 'Exploitation',
        subtitle: 'Terrains, parcelles, cycles de culture et lots d’animaux',
        farmScoped: true,
        body: Column(
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: FkSpacing.md),
              child: TabBar(
                tabs: [
                  Tab(icon: Icon(Icons.landscape_outlined), text: 'Terrains'),
                  Tab(icon: Icon(Icons.grass), text: 'Parcelles'),
                  Tab(icon: Icon(Icons.pets_outlined), text: 'Lots d’animaux'),
                ],
              ),
            ),
            Expanded(child: TabBarView(children: [_LandsTab(), _PlotsTab(), _BatchesTab()])),
          ],
        ),
      ),
    );
  }
}

String? _farmPrefix(WidgetRef ref, String farmId) {
  final scope = ref.watch(farmScopeProvider).value;
  return scope != null && scope.isAll ? scope.farmName(farmId) : null;
}

class _LandsTab extends ConsumerWidget {
  const _LandsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncValueView(
      value: ref.watch(landsProvider),
      onRetry: () => retryFromOrganization(ref, landsProvider),
      isEmpty: (list) => list.isEmpty,
      empty: const EmptyView(title: 'Aucun terrain', icon: Icons.landscape_outlined),
      data: (lands) => PageListView(
        children: [
          const ConsolidatedScopeNotice(),
          for (final land in lands)
            Padding(
              padding: const EdgeInsets.only(bottom: FkSpacing.sm + 4),
              child: FkCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: const FkIconBadge(icon: Icons.landscape_outlined, color: FkColors.earth),
                  title: Text(land.name),
                  subtitle: Text(
                    [
                      ?_farmPrefix(ref, land.farmId),
                      '${hectares(land.surfaceHa)} · ${land.plotCount} parcelle(s) sur ${hectares(land.plotsSurfaceHa)}',
                      'Reste ${hectares(land.remainingSurfaceHa)} non découpé',
                      if (land.location != null)
                        'Coordonnées propres ${land.location!.label}${land.location!.isExample ? ' (exemple)' : ''}',
                    ].join(' · '),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlotsTab extends ConsumerWidget {
  const _PlotsTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final landNames = {for (final l in ref.watch(landsProvider).value ?? const <Land>[]) l.id: l.name};
    final canViewCycles = ref.watch(canViewCropCyclesProvider);
    final orgAsync = ref.watch(currentOrganizationProvider);
    final scopeAsync = ref.watch(farmScopeProvider);
    final currentUserId = ref.watch(taskCurrentUserIdProvider);
    final organizationId = orgAsync.isLoading || orgAsync.hasError ? null : orgAsync.value?.organization.id;
    final scope = scopeAsync.isLoading || scopeAsync.hasError ? null : scopeAsync.value;
    final managedFarmIds = scope?.farms.where((f) => f.isManager).map((f) => f.farm.id).toSet() ?? const <String>{};
    return AsyncValueView(
      value: ref.watch(plotsProvider),
      onRetry: () => retryFromOrganization(ref, plotsProvider),
      isEmpty: (list) => list.isEmpty,
      empty: const EmptyView(title: 'Aucune parcelle', icon: Icons.grass),
      data: (plots) => PageListView(
        children: [
          const ConsolidatedScopeNotice(),
          for (final plot in plots)
            Padding(
              padding: const EdgeInsets.only(bottom: FkSpacing.sm + 4),
              child: FkCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  key: Key('plot-item-${plot.id}'),
                  onTap: canViewCycles && organizationId != null && scope != null && currentUserId != null
                      ? () => showPlotCyclesDialog(
                          context,
                          organizationId: organizationId,
                          initialUserId: currentUserId,
                          plot: plot,
                          isFarmManager: managedFarmIds.contains(plot.farmId),
                        )
                      : null,
                  leading: const FkIconBadge(icon: Icons.crop_square, color: FkColors.teal),
                  title: Text(plot.name),
                  subtitle: Text(
                    [
                      ?_farmPrefix(ref, plot.farmId),
                      hectares(plot.surfaceHa),
                      if (landNames[plot.landId] case final land?) 'terrain $land',
                    ].join(' · '),
                  ),
                  trailing: FkStatusBadge(
                    label: plot.activeCycleId != null ? 'Cycle actif' : 'Sans cycle',
                    tone: plot.activeCycleId != null ? FkTone.success : FkTone.neutral,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _BatchesTab extends ConsumerWidget {
  const _BatchesTab();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return AsyncValueView(
      value: ref.watch(animalBatchesProvider),
      onRetry: () => retryFromOrganization(ref, animalBatchesProvider),
      isEmpty: (list) => list.isEmpty,
      empty: const EmptyView(title: 'Aucun lot d’animaux', icon: Icons.pets_outlined),
      data: (batches) => PageListView(
        children: [
          const ConsolidatedScopeNotice(),
          for (final batch in batches)
            Padding(
              padding: const EdgeInsets.only(bottom: FkSpacing.sm + 4),
              child: FkCard(
                padding: EdgeInsets.zero,
                child: ListTile(
                  leading: FkIconBadge(
                    icon: batch.species == Species.chicken ? Icons.egg_outlined : Icons.pets_outlined,
                    color: batch.species == Species.chicken ? FkColors.earth : FkColors.terracotta,
                  ),
                  title: Text(batch.name),
                  subtitle: Text(
                    [
                      ?_farmPrefix(ref, batch.farmId),
                      batch.species.label,
                      batch.building,
                      'entrée le ${formatLocalDate(batch.entryDate)}',
                      'effectif initial ${batch.initialCount}',
                    ].join(' · '),
                  ),
                  trailing: Text(
                    '${batch.currentCount}',
                    semanticsLabel: 'Effectif actuel ${batch.currentCount}',
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
