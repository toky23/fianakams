import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Source des données de l'application.
enum AppMode {
  /// Données fictives embarquées, aucun appel réseau.
  local,

  /// Serveur de développement local (`npm run dev`), données fictives.
  localApi,

  /// Backend réel, derrière une connexion Cognito hébergée (web uniquement pour l'instant).
  remote;

  bool get usesFictitiousData => this != AppMode.remote;

  String get label => switch (this) {
    AppMode.local => 'Mode local — données fictives',
    AppMode.localApi => 'API locale — données fictives',
    AppMode.remote => 'Mode connecté',
  };
}

class AppConfig {
  const AppConfig._({
    required this.mode,
    required this.apiBaseUrl,
    required this.configurationError,
    this.cognitoHost = '',
    this.cognitoClientId = '',
  });

  const AppConfig.local()
    : mode = AppMode.local,
      apiBaseUrl = null,
      configurationError = null,
      cognitoHost = '',
      cognitoClientId = '';

  final AppMode mode;
  final Uri? apiBaseUrl;

  /// Domaine de la connexion hébergée Cognito, sans schéma. Vide hors mode connecté.
  final String cognitoHost;

  /// Identifiant du client public Cognito (sans secret). Vide hors mode connecté.
  final String cognitoClientId;

  /// Message en français si la configuration de build est invalide.
  final String? configurationError;

  bool get isValid => configurationError == null;

  bool get hasCognito => mode == AppMode.remote && cognitoHost.isNotEmpty && cognitoClientId.isNotEmpty;

  static const defaultLocalApiUrl = 'http://localhost:3000';

  static final _hostPattern = RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$');
  static final _clientIdPattern = RegExp(r'^[A-Za-z0-9]{1,128}$');

  factory AppConfig.fromEnvironment() => AppConfig.resolve(
    rawMode: const String.fromEnvironment('FIANAKAMS_MODE'),
    rawApiBaseUrl: const String.fromEnvironment('FIANAKAMS_API_BASE_URL'),
    rawCognitoHost: const String.fromEnvironment('FIANAKAMS_COGNITO_HOST'),
    rawCognitoClientId: const String.fromEnvironment('FIANAKAMS_COGNITO_CLIENT_ID'),
    isRelease: kReleaseMode,
  );

  /// Les valeurs Cognito ne sont retenues qu'en mode connecté : les modes de démonstration
  /// n'ouvrent jamais de session, même si un build les reçoit par erreur.
  factory AppConfig.resolve({
    required String rawMode,
    required String rawApiBaseUrl,
    required bool isRelease,
    String rawCognitoHost = '',
    String rawCognitoClientId = '',
  }) {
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
    if (mode == AppMode.localApi) {
      return AppConfig._(mode: mode, apiBaseUrl: url, configurationError: null);
    }

    final cognitoHost = rawCognitoHost.trim().toLowerCase().replaceFirst(RegExp(r'^https://'), '').replaceAll('/', '');
    final cognitoClientId = rawCognitoClientId.trim();
    if (cognitoHost.isEmpty != cognitoClientId.isEmpty) {
      return invalid(mode, 'FIANAKAMS_COGNITO_HOST et FIANAKAMS_COGNITO_CLIENT_ID doivent être fournis ensemble.');
    }
    if (cognitoHost.isNotEmpty && !_hostPattern.hasMatch(cognitoHost)) {
      return invalid(mode, 'FIANAKAMS_COGNITO_HOST doit être un nom de domaine (ex. connexion.exemple.org).');
    }
    if (cognitoClientId.isNotEmpty && !_clientIdPattern.hasMatch(cognitoClientId)) {
      return invalid(mode, 'FIANAKAMS_COGNITO_CLIENT_ID invalide.');
    }
    return AppConfig._(
      mode: mode,
      apiBaseUrl: url,
      configurationError: null,
      cognitoHost: cognitoHost,
      cognitoClientId: cognitoClientId,
    );
  }
}

final appConfigProvider = Provider<AppConfig>(
  (ref) => throw UnimplementedError('appConfigProvider doit être surchargé au démarrage.'),
);
