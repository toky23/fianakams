import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/routes.dart';
import '../../../app/theme.dart';
import '../../../core/domain/decimal.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/land_acquisitions_repository.dart';
import '../domain/acquisition_responsibles.dart';
import '../domain/land_acquisition.dart';
import 'acquisition_responsibles_providers.dart';
import 'acquisition_views.dart';

const _noDestination = 'none';

/// Dossiers d'acquisition foncière visibles, filtrables par destination, état, échéance et responsable.
class LandAcquisitionsScreen extends ConsumerStatefulWidget {
  const LandAcquisitionsScreen({super.key});

  @override
  ConsumerState<LandAcquisitionsScreen> createState() => _LandAcquisitionsScreenState();
}

class _LandAcquisitionsScreenState extends ConsumerState<LandAcquisitionsScreen> {
  AcquisitionFilter _filter = const AcquisitionFilter();

  /// Filtre d'échéance local, indépendant des filtres de destination et d'état.
  AcquisitionDueFilter? _due;

  /// Choix de responsable ; il n'est transmis au serveur que s'il fait encore partie des choix proposés.
  ResponsibleSelection _responsible = ResponsibleSelection.all;

  @override
  Widget build(BuildContext context) {
    final farms = ref.watch(myFarmsProvider).value?.farms ?? const [];
    // Le filtre n'apparaît (et ne s'applique) qu'une fois les choix connus ; en cas d'échec, la liste reste complète.
    final responsibles = ref.watch(acquisitionResponsiblesProvider).value;
    final provider = landAcquisitionsProvider(
      AcquisitionFilter(
        destination: _filter.destination,
        status: _filter.status,
        responsibleUserId: responsibles == null ? null : _responsible.queryUserId(responsibles),
      ),
    );
    return PageScaffold(
      title: 'Acquisitions foncières',
      subtitle: 'Dossiers de suivi par terrain : démarches, vendeur, disponibilité',
      body: PageListView(
        children: [
          const AcquisitionNotice(),
          const SizedBox(height: FkSpacing.md),
          FkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Ferme de destination', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: FkSpacing.sm),
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.sm,
                  children: [
                    for (final (value, label) in [
                      (null, 'Toutes'),
                      for (final f in farms) (f.farm.id, f.farm.name),
                      (_noDestination, 'Ferme non définie'),
                    ])
                      ChoiceChip(
                        label: Text(label),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        selected: _filter.destination == value,
                        onSelected: (_) =>
                            setState(() => _filter = AcquisitionFilter(destination: value, status: _filter.status)),
                      ),
                  ],
                ),
                const SizedBox(height: FkSpacing.sm),
                // Panneau de filtres compact (puces à hauteur réduite, état et échéance sur la même ligne
                // quand la largeur le permet) : la liste, ou son état vide, reste visible dès l'ouverture.
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownMenu<AcquisitionStatus?>(
                      key: const Key('acquisition-status-filter'),
                      label: const Text('État'),
                      initialSelection: _filter.status,
                      onSelected: (value) =>
                          setState(() => _filter = AcquisitionFilter(destination: _filter.destination, status: value)),
                      dropdownMenuEntries: [
                        const DropdownMenuEntry(value: null, label: 'Tous'),
                        for (final s in AcquisitionStatus.values) DropdownMenuEntry(value: s, label: s.label),
                      ],
                    ),
                    if (responsibles != null && responsibles.canFilter)
                      _ResponsibleFilter(
                        responsibles: responsibles,
                        selection: _responsible,
                        onSelected: (value) => setState(() => _responsible = value),
                      ),
                    Text('Échéance', style: Theme.of(context).textTheme.labelLarge),
                    for (final (value, label) in [
                      (null, 'Toutes'),
                      for (final due in AcquisitionDueFilter.values) (due, due.label),
                    ])
                      ChoiceChip(
                        key: Key('acquisition-due-filter-${value?.name ?? 'all'}'),
                        label: Text(label),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        padding: const EdgeInsets.symmetric(horizontal: 2),
                        labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                        showCheckmark: false,
                        selected: _due == value,
                        onSelected: (_) => setState(() => _due = value),
                      ),
                  ],
                ),
                if (responsibles?.limitation case final note?)
                  Padding(
                    padding: const EdgeInsets.only(top: FkSpacing.xs),
                    child: Text(
                      note,
                      key: const Key('acquisition-responsible-note'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: FkSpacing.md),
          AsyncValueView(
            value: ref.watch(provider).whenData((items) => AcquisitionDueFilter.apply(items, _due)),
            onRetry: () => retryFromOrganization(ref, provider),
            isEmpty: (list) => list.isEmpty,
            empty: const EmptyView(
              title: 'Aucun dossier foncier',
              message:
                  'Aucun dossier ne correspond aux filtres, ou votre compte n’a pas de droit sur les dossiers fonciers.',
              icon: Icons.landscape_outlined,
            ),
            data: (items) => Column(
              children: [
                for (final item in items) ...[_AcquisitionCard(item: item), const SizedBox(height: FkSpacing.md)],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Filtre par responsable : « Tous », « Mes dossiers » si l'identité est fiable, puis les responsables
/// dont le nom est déjà accessible. Une liste déroulante, comme l'état, garde le panneau compact sur
/// téléphone quel que soit le nombre de responsables. Aucun identifiant n'est affiché.
class _ResponsibleFilter extends StatelessWidget {
  const _ResponsibleFilter({required this.responsibles, required this.selection, required this.onSelected});

  final AcquisitionResponsibles responsibles;
  final ResponsibleSelection selection;
  final ValueChanged<ResponsibleSelection> onSelected;

  @override
  Widget build(BuildContext context) {
    final applicable = selection.effective(responsibles);
    return KeyedSubtree(
      key: const Key('acquisition-responsible-filter'),
      // La clé suit le choix applicable : le champ se réinitialise si ce choix disparaît.
      child: DropdownMenu<ResponsibleSelection>(
        key: ValueKey(applicable),
        label: const Text('Responsable'),
        initialSelection: applicable,
        onSelected: (value) => onSelected(value ?? ResponsibleSelection.all),
        dropdownMenuEntries: [
          const DropdownMenuEntry(value: ResponsibleSelection.all, label: 'Tous'),
          if (responsibles.currentUserId != null)
            const DropdownMenuEntry(value: ResponsibleSelection.mine, label: 'Mes dossiers'),
          for (final choice in responsibles.named)
            DropdownMenuEntry(value: ResponsibleSelection.member(choice.userId), label: choice.label),
        ],
      ),
    );
  }
}

class _AcquisitionCard extends StatelessWidget {
  const _AcquisitionCard({required this.item});
  final LandAcquisitionSummary item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final surface = item.measuredSurfaceHa ?? item.announcedSurfaceHa;
    return FkCard(
      padding: EdgeInsets.zero,
      child: InkWell(
        onTap: () => context.go(AppRoutes.landAcquisition(item.id)),
        child: Padding(
          padding: const EdgeInsets.all(FkSpacing.md),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const FkIconBadge(icon: Icons.landscape_outlined, color: FkColors.earth),
                  const SizedBox(width: FkSpacing.sm + 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(item.name, style: theme.textTheme.titleMedium),
                        Text(
                          [
                            item.reference,
                            '${item.region} · ${item.commune}',
                            if (surface != null)
                              '${ExactDecimal.display(surface)} ha ${item.measuredSurfaceHa != null ? 'mesurés' : 'annoncés'}',
                          ].join(' · '),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right),
                ],
              ),
              const SizedBox(height: FkSpacing.sm),
              Wrap(
                spacing: FkSpacing.sm,
                runSpacing: FkSpacing.xs,
                children: [
                  FkStatusBadge(label: item.status.label, tone: acquisitionStatusTone(item.status)),
                  FkStatusBadge(
                    label: item.destinationFarmName ?? (item.destinationFarmId == null ? 'Ferme non définie' : 'Ferme'),
                    tone: item.destinationFarmId == null ? FkTone.warning : FkTone.neutral,
                    icon: Icons.location_on_outlined,
                  ),
                ],
              ),
              const SizedBox(height: FkSpacing.md),
              AcquisitionAxes(summary: item, seller: item.sellerPayment),
            ],
          ),
        ),
      ),
    );
  }
}
