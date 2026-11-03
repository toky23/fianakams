import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/ui/fk_card.dart';
import '../core/ui/responsive.dart';
import '../features/farms/presentation/farm_selector.dart';
import '../features/organization/presentation/organization_providers.dart';
import 'shell.dart';
import 'theme.dart';

/// Page principale : barre d'application sur téléphone, en-tête clair sur tablette et ordinateur.
/// `farmScoped` affiche le sélecteur de ferme : les données de la page suivent ce périmètre.
class PageScaffold extends StatelessWidget {
  const PageScaffold({
    super.key,
    required this.title,
    required this.body,
    this.subtitle,
    this.farmScoped = false,
    this.leading,
  });

  final String title;
  final String? subtitle;
  final Widget body;
  final bool farmScoped;
  final Widget? leading;

  static const maxContentWidth = 1280.0;

  @override
  Widget build(BuildContext context) {
    final compact = ScreenSize.of(context) == ScreenSize.compact;
    final content = Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: maxContentWidth),
        child: body,
      ),
    );
    if (compact) {
      return Scaffold(
        appBar: AppBar(
          leading: leading,
          title: Text(title),
          actions: const [NotificationsButton()],
          bottom: farmScoped
              ? const PreferredSize(
                  preferredSize: Size.fromHeight(60),
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(FkSpacing.md, 0, FkSpacing.md, FkSpacing.sm),
                    child: FarmSelector(expand: true),
                  ),
                )
              : null,
        ),
        body: content,
      );
    }
    return Scaffold(
      body: SafeArea(
        left: false,
        child: Column(
          children: [
            _DesktopHeader(title: title, subtitle: subtitle, farmScoped: farmScoped, leading: leading),
            Expanded(child: content),
          ],
        ),
      ),
    );
  }
}

class _DesktopHeader extends StatelessWidget {
  const _DesktopHeader({required this.title, required this.farmScoped, this.subtitle, this.leading});
  final String title;
  final String? subtitle;
  final bool farmScoped;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final expanded = ScreenSize.of(context) == ScreenSize.expanded;
    return Padding(
      padding: const EdgeInsets.fromLTRB(FkSpacing.lg, FkSpacing.lg, FkSpacing.lg, FkSpacing.sm),
      child: Row(
        children: [
          if (leading != null) ...[leading!, const SizedBox(width: FkSpacing.sm)],
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Semantics(header: true, child: Text(title, style: theme.textTheme.headlineSmall)),
                if (subtitle != null)
                  Text(subtitle!, style: theme.textTheme.bodyMedium?.copyWith(color: FkColors.textMuted)),
              ],
            ),
          ),
          if (farmScoped) ...[const Flexible(child: FarmSelector()), const SizedBox(width: FkSpacing.sm)],
          const NotificationsButton(),
          if (expanded) ...[const SizedBox(width: FkSpacing.sm), const _ProfileChip()],
        ],
      ),
    );
  }
}

class _ProfileChip extends ConsumerWidget {
  const _ProfileChip();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final current = ref.watch(currentOrganizationProvider).value;
    final theme = Theme.of(context);
    return FkCard(
      padding: const EdgeInsets.symmetric(horizontal: FkSpacing.sm + 4, vertical: FkSpacing.sm),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const CircleAvatar(
            radius: 16,
            backgroundColor: FkColors.forestSoft,
            child: Icon(Icons.person_outline, size: 18, color: FkColors.forest),
          ),
          const SizedBox(width: FkSpacing.sm),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 200),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  current?.organization.name ?? 'Entreprise',
                  style: theme.textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  current?.roles.map((r) => r.label).join(' · ') ?? '…',
                  style: theme.textTheme.bodySmall,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Liste défilante avec marges adaptées à la taille d'écran.
class PageListView extends StatelessWidget {
  const PageListView({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final compact = ScreenSize.of(context) == ScreenSize.compact;
    final horizontal = compact ? FkSpacing.md : FkSpacing.lg;
    return ListView(
      padding: EdgeInsets.fromLTRB(horizontal, FkSpacing.md, horizontal, FkSpacing.xl),
      children: children,
    );
  }
}

/// Carte d'information signalant une fonction prévue à une étape ultérieure.
class PlannedFeatureCard extends StatelessWidget {
  const PlannedFeatureCard({super.key, required this.title, required this.message, this.icon});
  final String title;
  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FkCard(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          FkIconBadge(icon: icon ?? Icons.construction_outlined, color: FkColors.info),
          const SizedBox(width: FkSpacing.sm + 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                const SizedBox(height: FkSpacing.xs),
                Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: FkColors.textMuted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
