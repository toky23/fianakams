import 'package:flutter/material.dart';

import '../../app/theme.dart';

/// Carte de base : surface blanche, coins arrondis, bordure fine et ombre discrète.
class FkCard extends StatelessWidget {
  const FkCard({super.key, required this.child, this.padding = const EdgeInsets.all(FkSpacing.md)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: FkColors.surface,
        borderRadius: BorderRadius.circular(FkRadius.card),
        border: Border.all(color: FkColors.border),
        boxShadow: fkCardShadow,
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(FkRadius.card),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// Carte titrée : en-tête (titre, sous-titre, action) puis contenu.
class FkSectionCard extends StatelessWidget {
  const FkSectionCard({
    super.key,
    required this.title,
    required this.child,
    this.subtitle,
    this.trailing,
    this.contentPadding = const EdgeInsets.fromLTRB(FkSpacing.md, 0, FkSpacing.md, FkSpacing.md),
  });

  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Widget child;
  final EdgeInsetsGeometry contentPadding;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return FkCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(FkSpacing.md, FkSpacing.md, FkSpacing.sm, FkSpacing.md),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Semantics(header: true, child: Text(title, style: theme.textTheme.titleMedium)),
                      if (subtitle != null) Text(subtitle!, style: theme.textTheme.bodySmall),
                    ],
                  ),
                ),
                ?trailing,
              ],
            ),
          ),
          Padding(padding: contentPadding, child: child),
        ],
      ),
    );
  }
}

/// Pastille d'icône teintée, utilisée par les cartes et le menu.
class FkIconBadge extends StatelessWidget {
  const FkIconBadge({super.key, required this.icon, required this.color, this.size = 40});
  final IconData icon;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(FkRadius.control),
      ),
      child: Icon(icon, color: color, size: size * 0.55),
    );
  }
}
