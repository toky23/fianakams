// Disposition (pastille d'icône teintée, valeur, jauge) adaptée du modèle
// Flutter Responsive Admin Dashboard (© 2021 Abu Anwar MD Abdullah, licence MIT
// — voir THIRD_PARTY_NOTICES.md).
import 'package:flutter/material.dart';

import '../../app/theme.dart';
import 'fk_card.dart';

/// Carte d'indicateur. `value` vaut null pendant le chargement ; `unavailable` signale un indicateur non calculé.
class FkStatCard extends StatelessWidget {
  const FkStatCard({
    super.key,
    required this.icon,
    required this.color,
    required this.label,
    required this.value,
    this.caption,
    this.progress,
    this.unavailable = false,
    this.hasError = false,
  });

  final IconData icon;
  final Color color;
  final String label;
  final String? value;
  final String? caption;

  /// Proportion entre 0 et 1 ; la jauge est masquée si null.
  final double? progress;
  final bool unavailable;
  final bool hasError;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shown = hasError ? 'Indisponible' : (value ?? '…');
    final accent = unavailable ? FkColors.neutral : color;
    return Semantics(
      container: true,
      label: '$label : $shown${caption != null ? '. $caption' : ''}',
      excludeSemantics: true,
      child: FkCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                FkIconBadge(icon: icon, color: accent),
                const SizedBox(width: FkSpacing.sm + 4),
                Expanded(
                  child: Text(
                    label,
                    style: theme.textTheme.bodyMedium?.copyWith(color: FkColors.textMuted),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: FkSpacing.md),
            Text(
              shown,
              style:
                  (unavailable || hasError || shown.length > 16
                          ? theme.textTheme.titleLarge
                          : theme.textTheme.headlineSmall)
                      ?.copyWith(color: unavailable || hasError ? FkColors.textMuted : FkColors.text),
              maxLines: shown.length > 16 ? 2 : 1,
              overflow: TextOverflow.ellipsis,
            ),
            if (progress != null) ...[
              const SizedBox(height: FkSpacing.sm),
              FkProgressLine(value: progress!, color: accent),
            ],
            if (caption != null) ...[
              const SizedBox(height: FkSpacing.sm),
              Text(caption!, style: theme.textTheme.bodySmall, maxLines: 2, overflow: TextOverflow.ellipsis),
            ],
          ],
        ),
      ),
    );
  }
}

class FkProgressLine extends StatelessWidget {
  const FkProgressLine({super.key, required this.value, required this.color});
  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(FkRadius.pill),
      child: LinearProgressIndicator(
        value: value.clamp(0, 1),
        minHeight: 6,
        color: color,
        backgroundColor: color.withValues(alpha: 0.12),
      ),
    );
  }
}

/// Grille de cartes d'indicateurs dont le nombre de colonnes suit la largeur disponible.
class FkStatGrid extends StatelessWidget {
  const FkStatGrid({super.key, required this.children, this.minTileWidth = 200});
  final List<Widget> children;
  final double minTileWidth;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const gap = FkSpacing.md;
        final fit = ((constraints.maxWidth + gap) / (minTileWidth + gap)).floor().clamp(1, 4);
        // Évite une carte orpheline : 4 cartes se rangent en 4, 2 ou 1 colonnes.
        final columns = children.length == 4 && fit == 3 ? 2 : fit;
        final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [for (final child in children) SizedBox(width: width, child: child)],
        );
      },
    );
  }
}
