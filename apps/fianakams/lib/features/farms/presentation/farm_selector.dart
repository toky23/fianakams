import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../domain/farm.dart';
import 'farm_providers.dart';

String farmAccessLabel(MyFarm farm) =>
    farm.viaOrganization ? 'Toutes fermes (entreprise)' : farm.roles.map((r) => r.label).join(' · ');

/// Sélecteur du périmètre : une ferme accessible, ou « Toutes les fermes » si la
/// consolidation est autorisée. Les fermes non affectées n'apparaissent jamais.
class FarmSelector extends ConsumerWidget {
  const FarmSelector({super.key, this.expand = false});

  /// Occupe toute la largeur (barre sous le titre sur téléphone).
  final bool expand;

  Future<void> _choose(BuildContext context, WidgetRef ref, FarmDirectory directory, FarmScope scope) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(title: Text('Choisir le périmètre'), subtitle: Text('Fermes qui vous sont accessibles')),
              if (directory.canConsolidate)
                ListTile(
                  leading: const FkIconBadge(icon: Icons.layers_outlined, color: FkColors.forest),
                  title: const Text('Toutes les fermes'),
                  subtitle: Text('Vue consolidée · ${directory.farms.length} ferme(s) incluse(s)'),
                  selected: scope.isAll,
                  onTap: () => Navigator.of(context).pop(allFarmsSelection),
                ),
              for (final farm in directory.farms)
                ListTile(
                  leading: const FkIconBadge(icon: Icons.location_on_outlined, color: FkColors.teal),
                  title: Text(farm.farm.name),
                  subtitle: Text('${farm.farm.region} · ${farmAccessLabel(farm)}'),
                  selected: !scope.isAll && scope.single?.farm.id == farm.farm.id,
                  onTap: () => Navigator.of(context).pop(farm.farm.id),
                ),
            ],
          ),
        ),
      ),
    );
    if (choice != null) ref.read(farmSelectionProvider.notifier).select(choice);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final scope = ref.watch(farmScopeProvider).value;
    final directory = ref.watch(myFarmsProvider).value;
    final label = scope?.label ?? 'Fermes…';
    final single = directory != null && directory.farms.length <= 1 && !directory.canConsolidate;
    final content = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Icon(
          scope?.isAll ?? false ? Icons.layers_outlined : Icons.location_on_outlined,
          size: 18,
          color: FkColors.forest,
        ),
        const SizedBox(width: FkSpacing.sm),
        Flexible(
          fit: expand ? FlexFit.tight : FlexFit.loose,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: expand ? double.infinity : 240),
            child: Text(label, style: theme.textTheme.labelLarge, overflow: TextOverflow.ellipsis),
          ),
        ),
        if (!single) ...[const SizedBox(width: FkSpacing.xs), const Icon(Icons.expand_more, size: 20)],
      ],
    );
    return Semantics(
      button: !single,
      label: single ? 'Ferme : $label' : 'Ferme active : $label. Changer de ferme',
      excludeSemantics: true,
      child: Material(
        color: FkColors.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(FkRadius.control),
          side: const BorderSide(color: FkColors.border),
        ),
        child: InkWell(
          key: const Key('farm-selector'),
          borderRadius: BorderRadius.circular(FkRadius.control),
          onTap: directory == null || scope == null || single ? null : () => _choose(context, ref, directory, scope),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: FkSpacing.sm + 4, vertical: 10),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// Rappel des sites inclus quand la vue est consolidée.
class ConsolidatedScopeNotice extends ConsumerWidget {
  const ConsolidatedScopeNotice({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(farmScopeProvider).value;
    if (scope == null || !scope.isAll) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: FkSpacing.md),
      child: Container(
        padding: const EdgeInsets.all(FkSpacing.sm + 4),
        decoration: BoxDecoration(color: FkColors.forestSoft, borderRadius: BorderRadius.circular(FkRadius.control)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.layers_outlined, size: 18, color: FkColors.forestDark),
            const SizedBox(width: FkSpacing.sm),
            Expanded(
              child: Text(
                'Vue consolidée de vos fermes accessibles : ${scope.farms.map((f) => f.farm.name).join(', ')}. '
                'Chaque élément est compté une seule fois.',
                style: theme.textTheme.bodySmall?.copyWith(color: FkColors.forestDark),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
