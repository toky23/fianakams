import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/ui/fk_card.dart';
import '../core/ui/responsive.dart';
import '../features/notifications/presentation/notifications_providers.dart';
import 'routes.dart';
import 'theme.dart';

class AppDestination {
  const AppDestination(this.label, this.icon, this.selectedIcon, this.path);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final String path;
}

/// L'ordre correspond aux branches de `StatefulShellRoute` dans le routeur.
const appDestinations = [
  AppDestination('Accueil', Icons.space_dashboard_outlined, Icons.space_dashboard, AppRoutes.dashboard),
  AppDestination('Tâches', Icons.task_alt_outlined, Icons.task_alt, AppRoutes.tasks),
  AppDestination('Exploitation', Icons.agriculture_outlined, Icons.agriculture, AppRoutes.operations),
  AppDestination('Finances', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet, AppRoutes.finance),
  AppDestination('Fermes', Icons.holiday_village_outlined, Icons.holiday_village, AppRoutes.farms),
  AppDestination('Acquisitions foncières', Icons.landscape_outlined, Icons.landscape, AppRoutes.landAcquisitions),
  AppDestination('Assistant', Icons.auto_awesome_outlined, Icons.auto_awesome, AppRoutes.assistant),
  AppDestination('Notifications', Icons.notifications_outlined, Icons.notifications, AppRoutes.notifications),
  AppDestination('Paramètres', Icons.settings_outlined, Icons.settings, AppRoutes.settings),
];

final _notificationsIndex = appDestinations.indexWhere((d) => d.path == AppRoutes.notifications);

/// Groupes du menu latéral (indices dans [appDestinations]).
const _menuSections = [
  ('Pilotage', [0, 3]),
  ('Travail', [1, 2]),
  ('Sites et foncier', [4, 5]),
  ('Outils', [6]),
];
const _menuFooter = [7, 8];

/// Nombre de destinations directes de la barre inférieure ; les autres passent par « Plus ».
const _mobilePrimaryCount = 4;

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.navigationShell});
  final StatefulNavigationShell navigationShell;

  void _go(int index) {
    navigationShell.goBranch(index, initialLocation: index == navigationShell.currentIndex);
  }

  Future<void> _openMore(BuildContext context) async {
    final index = await showModalBottomSheet<int>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (var i = _mobilePrimaryCount; i < appDestinations.length; i++)
              ListTile(
                leading: Icon(appDestinations[i].icon),
                title: Text(appDestinations[i].label),
                selected: i == navigationShell.currentIndex,
                onTap: () => Navigator.of(context).pop(i),
              ),
          ],
        ),
      ),
    );
    if (index != null) _go(index);
  }

  @override
  Widget build(BuildContext context) {
    final size = ScreenSize.of(context);
    if (size == ScreenSize.compact) {
      final current = navigationShell.currentIndex;
      return Scaffold(
        body: navigationShell,
        bottomNavigationBar: NavigationBar(
          selectedIndex: current < _mobilePrimaryCount ? current : _mobilePrimaryCount,
          onDestinationSelected: (index) => index < _mobilePrimaryCount ? _go(index) : _openMore(context),
          destinations: [
            for (final d in appDestinations.take(_mobilePrimaryCount))
              NavigationDestination(icon: Icon(d.icon), selectedIcon: Icon(d.selectedIcon), label: d.label),
            const NavigationDestination(
              icon: Icon(Icons.more_horiz),
              selectedIcon: Icon(Icons.more_horiz),
              label: 'Plus',
            ),
          ],
        ),
      );
    }
    return Scaffold(
      body: Row(
        children: [
          SideMenu(collapsed: size == ScreenSize.medium, selectedIndex: navigationShell.currentIndex, onSelected: _go),
          Expanded(child: navigationShell),
        ],
      ),
    );
  }
}

class SideMenu extends ConsumerWidget {
  const SideMenu({super.key, required this.collapsed, required this.selectedIndex, required this.onSelected});

  final bool collapsed;
  final int selectedIndex;
  final ValueChanged<int> onSelected;

  static const expandedWidth = 264.0;
  static const collapsedWidth = 84.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final unread = ref.watch(unreadNotificationCountProvider) ?? 0;

    Widget item(int index) => _SideMenuItem(
      destination: appDestinations[index],
      selected: index == selectedIndex,
      collapsed: collapsed,
      badge: index == _notificationsIndex && unread > 0 ? unread : null,
      onTap: () => onSelected(index),
    );

    return Container(
      width: collapsed ? collapsedWidth : expandedWidth,
      decoration: const BoxDecoration(
        color: FkColors.surface,
        border: Border(right: BorderSide(color: FkColors.border)),
      ),
      child: SafeArea(
        right: false,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(FkSpacing.md, FkSpacing.lg, FkSpacing.md, FkSpacing.md),
              child: Row(
                mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  const FkIconBadge(icon: Icons.eco, color: FkColors.forest, size: 44),
                  if (!collapsed) ...[
                    const SizedBox(width: FkSpacing.sm + 4),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Fianakams', style: theme.textTheme.titleMedium?.copyWith(color: FkColors.forestDark)),
                          Text('Gestion agricole familiale', style: theme.textTheme.bodySmall),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: FkSpacing.sm + 4),
                children: [
                  for (final (title, indices) in _menuSections) ...[
                    if (!collapsed)
                      Padding(
                        padding: const EdgeInsets.fromLTRB(FkSpacing.sm + 4, FkSpacing.md, 0, FkSpacing.xs),
                        child: Text(
                          title.toUpperCase(),
                          style: theme.textTheme.labelSmall?.copyWith(color: FkColors.textMuted, letterSpacing: 0.8),
                        ),
                      )
                    else
                      const SizedBox(height: FkSpacing.md),
                    for (final index in indices) item(index),
                  ],
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.all(FkSpacing.sm + 4),
              child: Column(children: [for (final index in _menuFooter) item(index)]),
            ),
          ],
        ),
      ),
    );
  }
}

class _SideMenuItem extends StatelessWidget {
  const _SideMenuItem({
    required this.destination,
    required this.selected,
    required this.collapsed,
    required this.onTap,
    this.badge,
  });

  final AppDestination destination;
  final bool selected;
  final bool collapsed;
  final VoidCallback onTap;
  final int? badge;

  @override
  Widget build(BuildContext context) {
    final color = selected ? FkColors.forest : FkColors.textMuted;
    Widget icon = Icon(selected ? destination.selectedIcon : destination.icon, color: color);
    if (badge != null) icon = Badge(label: Text('$badge'), child: icon);
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(FkRadius.control));

    final tile = Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Material(
        color: selected ? FkColors.forestSoft : Colors.transparent,
        shape: shape,
        child: InkWell(
          customBorder: shape,
          onTap: onTap,
          child: Semantics(
            selected: selected,
            button: true,
            label: badge != null ? '${destination.label}, $badge non lues' : destination.label,
            excludeSemantics: true,
            child: SizedBox(
              height: 48,
              child: Row(
                mainAxisAlignment: collapsed ? MainAxisAlignment.center : MainAxisAlignment.start,
                children: [
                  if (!collapsed) const SizedBox(width: FkSpacing.sm + 4),
                  icon,
                  if (!collapsed) ...[
                    const SizedBox(width: FkSpacing.sm + 4),
                    Expanded(
                      child: Text(
                        destination.label,
                        style: TextStyle(
                          color: selected ? FkColors.forestDark : FkColors.text,
                          fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return collapsed ? Tooltip(message: destination.label, child: tile) : tile;
  }
}

/// Bouton de notifications avec compteur, pour les en-têtes de page.
class NotificationsButton extends ConsumerWidget {
  const NotificationsButton({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = ref.watch(unreadNotificationCountProvider) ?? 0;
    return IconButton(
      tooltip: unread > 0 ? 'Notifications ($unread non lues)' : 'Notifications',
      onPressed: () => context.go(AppRoutes.notifications),
      icon: Badge(isLabelVisible: unread > 0, label: Text('$unread'), child: const Icon(Icons.notifications_outlined)),
    );
  }
}
