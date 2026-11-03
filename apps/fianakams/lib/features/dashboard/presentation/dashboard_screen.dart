import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/routes.dart';
import '../../../app/theme.dart';
import '../../../core/ui/donut_chart.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/responsive.dart';
import '../../../core/ui/stat_card.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/domain/decimal.dart';
import '../../crops/presentation/crops_providers.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../livestock/domain/animal_batch.dart';
import '../../livestock/presentation/livestock_providers.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../../organization/domain/organization.dart';
import '../../organization/presentation/organization_providers.dart';
import '../../tasks/domain/task_item.dart';
import '../../tasks/presentation/task_views.dart';
import '../../tasks/presentation/tasks_providers.dart';
import '../../weather/presentation/weather_panel.dart';

class DashboardScreen extends ConsumerWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return PageScaffold(
      title: 'Tableau de bord',
      subtitle: 'Vue d’ensemble de la ferme choisie',
      farmScoped: true,
      body: AsyncValueView(
        value: ref.watch(farmScopeProvider),
        onRetry: () => retryFromOrganization(ref, myFarmsProvider),
        data: (scope) {
          final current = ref.watch(currentOrganizationProvider).requireValue;
          final weather = WeatherPanel(key: ValueKey(scope.farms.map((f) => f.farm.id).join()), farms: scope.farms);
          return PageListView(
            children: [
              _WelcomeCard(current: current, scope: scope),
              const _SectionTitle('Exploitation'),
              const ConsolidatedScopeNotice(),
              const _OperationsStats(),
              const _SectionTitle('Finances'),
              const _FinanceStats(),
              const SizedBox(height: FkSpacing.lg),
              LayoutBuilder(
                builder: (context, constraints) {
                  if (constraints.maxWidth < twoColumnMinContentWidth) {
                    return Column(
                      children: [
                        weather,
                        const SizedBox(height: FkSpacing.md),
                        const _UpcomingTasksCard(),
                        const SizedBox(height: FkSpacing.md),
                        const _TaskBreakdownCard(),
                        const SizedBox(height: FkSpacing.md),
                        const _LivestockCard(),
                        const SizedBox(height: FkSpacing.md),
                        const _RecentNotificationsCard(),
                      ],
                    );
                  }
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Expanded(
                        flex: 5,
                        child: Column(
                          children: [
                            _UpcomingTasksCard(),
                            SizedBox(height: FkSpacing.md),
                            _LivestockCard(),
                            SizedBox(height: FkSpacing.md),
                            _TaskBreakdownCard(),
                          ],
                        ),
                      ),
                      const SizedBox(width: FkSpacing.md),
                      Expanded(
                        flex: 4,
                        child: Column(
                          children: [
                            weather,
                            const SizedBox(height: FkSpacing.md),
                            const _RecentNotificationsCard(),
                          ],
                        ),
                      ),
                    ],
                  );
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: FkSpacing.lg, bottom: FkSpacing.sm + 4),
      child: Semantics(header: true, child: Text(text, style: Theme.of(context).textTheme.titleMedium)),
    );
  }
}

class _WelcomeCard extends StatelessWidget {
  const _WelcomeCard({required this.current, required this.scope});
  final MyOrganization current;
  final FarmScope scope;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final org = current.organization;
    const onForest = Colors.white;
    Widget pill(IconData icon, String label) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(FkRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: onForest),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              style: theme.textTheme.labelMedium?.copyWith(color: onForest),
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.all(FkSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(FkRadius.card),
        gradient: const LinearGradient(
          colors: [FkColors.forest, FkColors.forestDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: fkCardShadow,
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(scope.label, style: theme.textTheme.titleLarge?.copyWith(color: onForest)),
                const SizedBox(height: FkSpacing.xs),
                Text(
                  scope.single == null
                      ? '${org.name} · ${scope.farms.length} fermes accessibles'
                      : '${org.name} · ${scope.single!.farm.region} · ${scope.single!.farm.commune}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: onForest.withValues(alpha: 0.85)),
                ),
                const SizedBox(height: FkSpacing.md),
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.sm,
                  children: [
                    if (org.isFictitious) pill(Icons.science_outlined, 'Fictive'),
                    pill(Icons.payments_outlined, 'Devise ${org.currencyCode}'),
                    pill(Icons.schedule, 'Fuseau ${org.timezone}'),
                    if (scope.single case final farm?) ...[
                      for (final activity in farm.farm.activities) pill(Icons.spa_outlined, activity.label),
                      pill(Icons.badge_outlined, farmAccessLabel(farm)),
                    ] else
                      for (final role in current.roles) pill(Icons.badge_outlined, role.label),
                  ],
                ),
              ],
            ),
          ),
          if (ScreenSize.of(context) != ScreenSize.compact)
            Icon(Icons.eco, size: 72, color: onForest.withValues(alpha: 0.18)),
        ],
      ),
    );
  }
}

class _OperationsStats extends ConsumerWidget {
  const _OperationsStats();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tasks = ref.watch(tasksProvider);
    final plots = ref.watch(plotsProvider);
    final lands = ref.watch(landsProvider);
    final batches = ref.watch(animalBatchesProvider);

    FkStatCard animals(Species species, IconData icon, Color color) {
      final list = batches.value?.where((b) => b.species == species).toList();
      final current = list?.fold<int>(0, (sum, b) => sum + b.currentCount);
      final initial = list?.fold<int>(0, (sum, b) => sum + b.initialCount);
      return FkStatCard(
        icon: icon,
        color: color,
        label: '${species.label} (effectif)',
        value: current?.toString(),
        hasError: batches.hasError,
        progress: initial != null && initial > 0 ? current! / initial : null,
        caption: initial != null ? '$initial à l’entrée · ${list!.length} lot(s)' : null,
      );
    }

    final taskList = tasks.value;
    final open = taskList?.where((t) => t.status.isOpen).length;
    final submitted = taskList?.where((t) => t.status == TaskStatus.submitted).length;
    final plotList = plots.value;
    final cultivated = plotList?.where((p) => p.activeCycleId != null).length;
    final landList = lands.value;
    final landSurface = landList == null ? null : ExactDecimal.sum(landList.map((l) => l.surfaceHa));
    final plotSurface = plotList == null ? null : ExactDecimal.sum(plotList.map((p) => p.surfaceHa));

    return FkStatGrid(
      children: [
        FkStatCard(
          icon: Icons.task_alt,
          color: FkColors.forest,
          label: 'Tâches ouvertes',
          value: open?.toString(),
          hasError: tasks.hasError,
          progress: taskList != null && taskList.isNotEmpty ? open! / taskList.length : null,
          caption: submitted != null ? '$submitted à valider' : null,
        ),
        FkStatCard(
          icon: Icons.landscape_outlined,
          color: FkColors.teal,
          label: 'Surface des terrains',
          value: landSurface == null ? null : '${ExactDecimal.display(ExactDecimal.format(landSurface))} ha',
          hasError: lands.hasError || plots.hasError,
          progress: landSurface != null && plotSurface != null && landSurface > BigInt.zero
              ? plotSurface / landSurface
              : null,
          caption: plotSurface != null
              ? '${ExactDecimal.display(ExactDecimal.format(plotSurface))} ha en parcelles · $cultivated cultivée(s)'
              : null,
        ),
        animals(Species.chicken, Icons.egg_outlined, FkColors.earth),
        animals(Species.pig, Icons.pets_outlined, FkColors.terracotta),
      ],
    );
  }
}

class _FinanceStats extends StatelessWidget {
  const _FinanceStats();

  static const _caption = 'Calcul serveur prévu à l’étape 2';

  @override
  Widget build(BuildContext context) {
    return const FkStatGrid(
      children: [
        FkStatCard(
          icon: Icons.account_balance_wallet_outlined,
          color: FkColors.forest,
          label: 'Trésorerie',
          value: 'Non calculée',
          unavailable: true,
          caption: _caption,
        ),
        FkStatCard(
          icon: Icons.volunteer_activism_outlined,
          color: FkColors.info,
          label: 'Apports familiaux',
          value: 'Non calculés',
          unavailable: true,
          caption: _caption,
        ),
        FkStatCard(
          icon: Icons.receipt_long_outlined,
          color: FkColors.terracotta,
          label: 'Dépenses d’exploitation',
          value: 'Non calculées',
          unavailable: true,
          caption: _caption,
        ),
        FkStatCard(
          icon: Icons.insights_outlined,
          color: FkColors.teal,
          label: 'Marge de gestion simplifiée',
          value: 'Non calculée',
          unavailable: true,
          caption: 'Pas un bénéfice comptable · étape 2',
        ),
      ],
    );
  }
}

class _UpcomingTasksCard extends ConsumerWidget {
  const _UpcomingTasksCard();

  static const _limit = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(farmScopeProvider).value;
    final farmLabel = scope != null && scope.isAll ? scope.farmName : null;
    return FkSectionCard(
      title: 'Tâches à suivre',
      subtitle: 'Tâches ouvertes, par date prévue',
      trailing: TextButton(onPressed: () => context.go(AppRoutes.tasks), child: const Text('Voir tout')),
      contentPadding: EdgeInsets.zero,
      child: AsyncValueView(
        value: ref.watch(tasksProvider).whenData((tasks) => tasks.where((t) => t.status.isOpen).take(_limit).toList()),
        onRetry: () => retryFromOrganization(ref, tasksProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucune tâche ouverte', icon: Icons.task_alt),
        data: (tasks) => LayoutBuilder(
          builder: (context, constraints) => constraints.maxWidth >= 520
              ? TaskTable(tasks: tasks, farmLabel: farmLabel)
              : Padding(
                  padding: const EdgeInsets.symmetric(horizontal: FkSpacing.md),
                  child: TaskCardList(tasks: tasks, farmLabel: farmLabel),
                ),
        ),
      ),
    );
  }
}

class _TaskBreakdownCard extends ConsumerWidget {
  const _TaskBreakdownCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FkSectionCard(
      title: 'Répartition des tâches',
      subtitle: 'Par état',
      child: AsyncValueView(
        value: ref.watch(tasksProvider),
        onRetry: () => retryFromOrganization(ref, tasksProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucune tâche'),
        data: (tasks) => FkDonutChart(
          centerLabel: 'tâches',
          segments: [
            for (final status in TaskStatus.values)
              FkDonutSegment(
                label: status.label,
                value: tasks.where((t) => t.status == status).length,
                color: taskStatusColor(status),
              ),
          ],
        ),
      ),
    );
  }
}

class _LivestockCard extends ConsumerWidget {
  const _LivestockCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scope = ref.watch(farmScopeProvider).value;
    return FkSectionCard(
      title: 'Élevages',
      subtitle: 'Effectif actuel rapporté à l’effectif d’entrée',
      trailing: TextButton(onPressed: () => context.go(AppRoutes.operations), child: const Text('Voir les lots')),
      child: AsyncValueView(
        value: ref.watch(animalBatchesProvider),
        onRetry: () => retryFromOrganization(ref, animalBatchesProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucun lot d’animaux', icon: Icons.pets_outlined),
        data: (batches) => Column(
          children: [
            for (final batch in batches)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: FkSpacing.sm),
                child: Row(
                  children: [
                    FkIconBadge(
                      icon: batch.species == Species.chicken ? Icons.egg_outlined : Icons.pets_outlined,
                      color: batch.species == Species.chicken ? FkColors.earth : FkColors.terracotta,
                    ),
                    const SizedBox(width: FkSpacing.sm + 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(batch.name, style: theme.textTheme.titleSmall)),
                              Text('${batch.currentCount} / ${batch.initialCount}'),
                            ],
                          ),
                          const SizedBox(height: 6),
                          FkProgressLine(
                            value: batch.initialCount == 0 ? 0 : batch.currentCount / batch.initialCount,
                            color: batch.species == Species.chicken ? FkColors.earth : FkColors.terracotta,
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${scope != null && scope.isAll ? '${scope.farmName(batch.farmId)} · ' : ''}'
                            '${batch.building} · entrée le ${formatLocalDate(batch.entryDate)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecentNotificationsCard extends ConsumerWidget {
  const _RecentNotificationsCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return FkSectionCard(
      title: 'Notifications récentes',
      subtitle: 'Concernant le périmètre choisi',
      trailing: TextButton(onPressed: () => context.go(AppRoutes.notifications), child: const Text('Tout voir')),
      child: AsyncValueView(
        value: ref.watch(notificationsProvider).whenData((list) {
          final farmIds = ref.watch(farmScopeProvider).value?.farms.map((f) => f.farm.id).toSet();
          return list.where((n) => n.farmId == null || farmIds == null || farmIds.contains(n.farmId)).take(3).toList();
        }),
        onRetry: () => retryFromOrganization(ref, notificationsProvider),
        isEmpty: (list) => list.isEmpty,
        empty: const EmptyView(title: 'Aucune notification', icon: Icons.notifications_none),
        data: (notifications) => Column(
          children: [
            for (final notification in notifications)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: FkSpacing.sm),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FkIconBadge(
                      icon: notification.read ? Icons.notifications_none : Icons.notifications_active,
                      color: notification.read ? FkColors.neutral : FkColors.forest,
                      size: 32,
                    ),
                    const SizedBox(width: FkSpacing.sm + 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            notification.title,
                            style: notification.read
                                ? theme.textTheme.bodyMedium
                                : theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Text(
                            '${notification.read ? 'Lue' : 'Non lue'} · ${formatTimestampUtc(notification.createdAt)}',
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
