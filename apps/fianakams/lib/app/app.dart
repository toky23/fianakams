import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/api/api_client.dart';
import '../core/config/app_config.dart';
import '../core/ui/mode_banner.dart';
import '../features/tasks/presentation/task_report_drafts_providers.dart';
import 'router.dart';
import 'theme.dart';

const _locale = Locale('fr');

class FianakamsApp extends ConsumerWidget {
  const FianakamsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    if (!config.isValid) {
      return MaterialApp(
        title: 'Fianakams',
        theme: buildTheme(),
        locale: _locale,
        supportedLocales: const [_locale],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: ConfigurationErrorScreen(message: config.configurationError!),
      );
    }
    return MaterialApp.router(
      title: 'Fianakams',
      theme: buildTheme(),
      locale: _locale,
      supportedLocales: const [_locale],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      routerConfig: ref.watch(routerProvider),
      builder: (context, child) {
        final content = ModeBannerFrame(child: child ?? const SizedBox.shrink());
        if (config.mode != AppMode.localApi || !ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl)) {
          return content;
        }
        return _LocalApiReportSyncLifecycle(child: content);
      },
    );
  }
}

/// Active la reprise automatique de la file de comptes rendus photo dès le démarrage
/// et au retour au premier plan de l'application (strictement en mode `localApi`).
class _LocalApiReportSyncLifecycle extends ConsumerStatefulWidget {
  const _LocalApiReportSyncLifecycle({required this.child});
  final Widget child;

  @override
  ConsumerState<_LocalApiReportSyncLifecycle> createState() => _LocalApiReportSyncLifecycleState();
}

class _LocalApiReportSyncLifecycleState extends ConsumerState<_LocalApiReportSyncLifecycle>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(ref.read(taskReportSyncControllerProvider.notifier).onAppResumed());
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(taskReportSyncControllerProvider);
    return widget.child;
  }
}

class ConfigurationErrorScreen extends StatelessWidget {
  const ConfigurationErrorScreen({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.settings_suggest_outlined, size: 48, color: theme.colorScheme.error),
                const SizedBox(height: 12),
                Text('Configuration invalide', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                Text(message, textAlign: TextAlign.center),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
