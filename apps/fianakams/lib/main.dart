import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_web_plugins/url_strategy.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'app/app.dart';
import 'core/config/app_config.dart';
import 'core/ui/formatters.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Adresses sans « # » : le retour Cognito arrive sur /auth/callback. Sans effet hors web.
  usePathUrlStrategy();
  await initializeDateFormatting(appLocale);
  runApp(
    ProviderScope(
      // Les nouvelles tentatives sont déclenchées par l'utilisateur depuis les états d'erreur.
      retry: (retryCount, error) => null,
      overrides: [appConfigProvider.overrideWithValue(AppConfig.fromEnvironment())],
      child: const FianakamsApp(),
    ),
  );
}
