// Seuils adaptés du modèle Flutter Responsive Admin Dashboard
// (© 2021 Abu Anwar MD Abdullah, licence MIT — voir THIRD_PARTY_NOTICES.md).
import 'package:flutter/widgets.dart';

enum ScreenSize {
  /// Téléphone : barre de navigation inférieure.
  compact,

  /// Tablette ou petite fenêtre : menu latéral réduit aux icônes.
  medium,

  /// Ordinateur : menu latéral complet.
  expanded;

  static const mediumMinWidth = 600.0;
  static const expandedMinWidth = 1100.0;

  static ScreenSize of(BuildContext context) => fromWidth(MediaQuery.sizeOf(context).width);

  static ScreenSize fromWidth(double width) {
    if (width >= expandedMinWidth) return ScreenSize.expanded;
    if (width >= mediumMinWidth) return ScreenSize.medium;
    return ScreenSize.compact;
  }
}

/// Largeur de contenu à partir de laquelle un panneau latéral s'affiche à côté du contenu principal.
const twoColumnMinContentWidth = 860.0;
