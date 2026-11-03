import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/config/app_config.dart';
import '../features/assistant/presentation/assistant_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/farms/presentation/farms_screen.dart';
import '../features/finance/presentation/finance_screen.dart';
import '../features/land_acquisitions/presentation/land_acquisition_detail_screen.dart';
import '../features/land_acquisitions/presentation/land_acquisitions_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/operations/presentation/operations_screen.dart';
import '../features/organization/presentation/sign_in_unavailable_screen.dart';
import '../features/settings/presentation/settings_screen.dart';
import '../features/tasks/presentation/tasks_screen.dart';
import 'not_found_screen.dart';
import 'routes.dart';
import 'shell.dart';

const Map<String, Widget> _screens = {
  AppRoutes.dashboard: DashboardScreen(),
  AppRoutes.tasks: TasksScreen(),
  AppRoutes.operations: OperationsScreen(),
  AppRoutes.finance: FinanceScreen(),
  AppRoutes.farms: FarmsScreen(),
  AppRoutes.landAcquisitions: LandAcquisitionsScreen(),
  AppRoutes.assistant: AssistantScreen(),
  AppRoutes.notifications: NotificationsScreen(),
  AppRoutes.settings: SettingsScreen(),
};

final Map<String, List<RouteBase>> _subRoutes = {
  AppRoutes.landAcquisitions: [
    GoRoute(
      path: ':acquisitionId',
      builder: (context, state) => LandAcquisitionDetailScreen(acquisitionId: state.pathParameters['acquisitionId']!),
    ),
  ],
};

GoRouter createRouter(AppMode mode, {String initialLocation = AppRoutes.dashboard}) {
  return GoRouter(
    initialLocation: mode == AppMode.remote ? AppRoutes.signIn : initialLocation,
    redirect: (context, state) {
      if (mode == AppMode.remote && state.matchedLocation != AppRoutes.signIn) {
        return AppRoutes.signIn;
      }
      return null;
    },
    errorBuilder: (context, state) => NotFoundScreen(location: state.uri.toString()),
    routes: [
      GoRoute(path: '/', redirect: (context, state) => AppRoutes.dashboard),
      StatefulShellRoute.indexedStack(
        builder: (context, state, navigationShell) => AppShell(navigationShell: navigationShell),
        branches: [
          for (final destination in appDestinations)
            StatefulShellBranch(
              routes: [
                GoRoute(
                  path: destination.path,
                  builder: (context, state) => _screens[destination.path]!,
                  routes: _subRoutes[destination.path] ?? const [],
                ),
              ],
            ),
        ],
      ),
      GoRoute(path: AppRoutes.signIn, builder: (context, state) => const SignInUnavailableScreen()),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final router = createRouter(ref.watch(appConfigProvider).mode);
  ref.onDispose(router.dispose);
  return router;
});
