import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source des données de l'application.
enum AppMode {
  /// Données fictives embarquées, aucun appel réseau.
  local,

  /// Serveur de développement local (`npm run dev`), données fictives.
  localApi,

  /// Backend AWS réel. Nécessite Cognito, non intégré à l'étape 0.
  remote;

  bool get usesFictitiousData => this != AppMode.remote;

  String get label => switch (this) {
    AppMode.local => 'Mode local — données fictives',
    AppMode.localApi => 'API locale — données fictives',
    AppMode.remote => 'Mode connecté',
  };
}

class AppConfig {
  const AppConfig._({required this.mode, required this.apiBaseUrl, required this.configurationError});

  const AppConfig.local() : mode = AppMode.local, apiBaseUrl = null, configurationError = null;

  final AppMode mode;
  final Uri? apiBaseUrl;

  /// Message en français si la configuration de build est invalide.
  final String? configurationError;

  bool get isValid => configurationError == null;

  static const defaultLocalApiUrl = 'http://localhost:3000';

  factory AppConfig.fromEnvironment() => AppConfig.resolve(
    rawMode: const String.fromEnvironment('FIANAKAMS_MODE'),
    rawApiBaseUrl: const String.fromEnvironment('FIANAKAMS_API_BASE_URL'),
    isRelease: kReleaseMode,
  );

  factory AppConfig.resolve({required String rawMode, required String rawApiBaseUrl, required bool isRelease}) {
    AppConfig invalid(AppMode mode, String message) =>
        AppConfig._(mode: mode, apiBaseUrl: null, configurationError: message);

    final mode = switch (rawMode.trim()) {
      '' when !isRelease => AppMode.local,
      'local' => AppMode.local,
      'local-api' => AppMode.localApi,
      'remote' => AppMode.remote,
      _ => null,
    };
    if (mode == null) {
      return invalid(
        AppMode.local,
        rawMode.trim().isEmpty
            ? 'Un build de production doit préciser FIANAKAMS_MODE '
                  '(local, local-api ou remote).'
            : 'FIANAKAMS_MODE « $rawMode » inconnu : utiliser local, '
                  'local-api ou remote.',
      );
    }

    if (mode == AppMode.local) {
      return AppConfig._(mode: mode, apiBaseUrl: null, configurationError: null);
    }

    final rawUrl = rawApiBaseUrl.trim().isEmpty && mode == AppMode.localApi ? defaultLocalApiUrl : rawApiBaseUrl.trim();
    final url = Uri.tryParse(rawUrl);
    if (rawUrl.isEmpty || url == null || !url.hasScheme || url.host.isEmpty) {
      return invalid(
        mode,
        'FIANAKAMS_API_BASE_URL doit être une URL complète '
        '(ex. https://api.exemple.org).',
      );
    }
    if (mode == AppMode.remote && url.scheme != 'https') {
      return invalid(mode, 'Le mode connecté exige une URL d’API en https.');
    }
    if (mode == AppMode.localApi && url.scheme != 'http' && url.scheme != 'https') {
      return invalid(mode, 'URL d’API locale invalide.');
    }
    return AppConfig._(mode: mode, apiBaseUrl: url, configurationError: null);
  }
}

final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError('appConfigProvider doit être surchargé au démarrage.'),
);
