import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../core/auth/auth_session.dart';
import '../core/config/app_config.dart';
import '../features/assistant/presentation/assistant_screen.dart';
import '../features/dashboard/presentation/dashboard_screen.dart';
import '../features/farms/presentation/farms_screen.dart';
import '../features/finance/presentation/finance_screen.dart';
import '../features/land_acquisitions/presentation/land_acquisition_detail_screen.dart';
import '../features/land_acquisitions/presentation/land_acquisitions_screen.dart';
import '../features/notifications/presentation/notifications_screen.dart';
import '../features/operations/presentation/operations_screen.dart';
import '../features/organization/presentation/auth_callback_screen.dart';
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

/// En mode connecté, tout passe par la connexion tant que [isSignedIn] est faux. La route de retour
/// n'existe que si la connexion web est disponible ([webSignIn]) ; les autres modes l'ignorent.
GoRouter createRouter(
  AppMode mode, {
  String initialLocation = AppRoutes.dashboard,
  bool webSignIn = false,
  bool Function()? isSignedIn,
  Listenable? refreshListenable,
}) {
  final remote = mode == AppMode.remote;
  final signedIn = isSignedIn ?? () => false;
  return GoRouter(
    initialLocation: remote && !signedIn() ? AppRoutes.signIn : initialLocation,
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      if (!remote) return null;
      final location = state.matchedLocation;
      final authenticated = signedIn();
      if (location == AppRoutes.authCallback && webSignIn) return authenticated ? AppRoutes.dashboard : null;
      if (authenticated) return location == AppRoutes.signIn ? AppRoutes.dashboard : null;
      return location == AppRoutes.signIn ? null : AppRoutes.signIn;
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
      if (remote && webSignIn)
        GoRoute(path: AppRoutes.authCallback, builder: (context, state) => const AuthCallbackScreen()),
    ],
  );
}

final routerProvider = Provider<GoRouter>((ref) {
  final mode = ref.watch(appConfigProvider).mode;
  final webSignIn = ref.watch(webSignInAvailableProvider);
  final sessionChanges = ValueNotifier(0);
  if (webSignIn) ref.listen(authControllerProvider, (_, _) => sessionChanges.value++);
  final router = createRouter(
    mode,
    webSignIn: webSignIn,
    isSignedIn: webSignIn ? () => ref.read(authControllerProvider.notifier).isSignedIn : null,
    refreshListenable: webSignIn ? sessionChanges : null,
  );
  ref.onDispose(() {
    router.dispose();
    sessionChanges.dispose();
  });
  return router;
});
