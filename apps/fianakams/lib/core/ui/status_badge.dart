import 'package:flutter/material.dart';

import '../../app/theme.dart';

enum FkTone {
  success(FkColors.success, Icons.check_circle_outline),
  warning(FkColors.warning, Icons.schedule),
  danger(FkColors.danger, Icons.error_outline),
  info(FkColors.info, Icons.info_outline),
  neutral(FkColors.neutral, Icons.radio_button_unchecked);

  const FkTone(this.color, this.icon);
  final Color color;
  final IconData icon;
}

/// Statut lisible sans la couleur : icône et libellé accompagnent toujours la teinte.
class FkStatusBadge extends StatelessWidget {
  const FkStatusBadge({super.key, required this.label, required this.tone, this.icon});
  final String label;
  final FkTone tone;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: tone.color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(FkRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon ?? tone.icon, size: 14, color: tone.color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              label,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.labelMedium?.copyWith(color: tone.color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}
