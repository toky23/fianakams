import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../domain/local_time.dart';
import 'browser_session.dart';
import 'pkce.dart';

/// Seul le jeton de renouvellement est conservé, et seulement pour l'onglet (`sessionStorage`).
/// Le jeton d'accès ne quitte pas la mémoire.
const _refreshKey = 'fianakams.refresh';
const _verifierKey = 'fianakams.pkce.verifier';
const _stateKey = 'fianakams.pkce.state';

const authCallbackPath = '/auth/callback';

const _notConfigured = 'La connexion n’est pas configurée pour ce build.';
const _webOnly = 'La connexion par navigateur est disponible sur le site web.';
const _refused = 'La connexion a été refusée ou annulée.';
const _unverified = 'La connexion n’a pas pu être vérifiée. Recommencez depuis « Se connecter ».';
const _exchangeFailed = 'La connexion a échoué. Réessayez depuis le courriel d’invitation.';
const _expired = 'Votre session a expiré. Reconnectez-vous.';
const _unreachable = 'Le service de connexion est injoignable. Vérifiez le réseau puis réessayez.';

@immutable
class AuthState {
  const AuthState({this.accessToken, this.expiresAt, this.error});

  final String? accessToken;
  final DateTime? expiresAt;

  /// Message en français, jamais repris des paramètres de retour ni des réponses du serveur.
  final String? error;

  bool isValidAt(DateTime now) =>
      accessToken != null && accessToken!.isNotEmpty && expiresAt != null && now.isBefore(expiresAt!);
}

/// Connexion hébergée Cognito : Authorization Code avec PKCE `S256`, client public sans secret.
class AuthController extends Notifier<AuthState> {
  Future<String?>? _refreshing;

  /// Incrémenté à chaque nouvelle tentative ou déconnexion : une réponse arrivée après coup est ignorée.
  int _generation = 0;

  AppConfig get _config => ref.read(appConfigProvider);
  BrowserSession get _browser => ref.read(browserSessionProvider);
  bool get _enabled => _config.hasCognito && _browser.supported;

  @override
  AuthState build() {
    final config = ref.watch(appConfigProvider);
    final browser = ref.watch(browserSessionProvider);
    if (config.hasCognito && browser.supported && (browser.read(_refreshKey) ?? '').isNotEmpty) {
      unawaited(Future.microtask(bearer));
    }
    return const AuthState();
  }

  bool get isSignedIn => state.isValidAt(ref.read(clockProvider)());

  void startSignIn() {
    if (!_config.hasCognito) return _publish(const AuthState(error: _notConfigured));
    if (!_browser.supported) return _publish(const AuthState(error: _webOnly));
    _generation++;
    final verifier = randomUrlToken();
    final attempt = randomUrlToken(16);
    _browser
      ..write(_verifierKey, verifier)
      ..write(_stateKey, attempt);
    final authorize = Uri.https(_config.cognitoHost, '/oauth2/authorize', {
      'response_type': 'code',
      'client_id': _config.cognitoClientId,
      'redirect_uri': _redirectUri,
      'scope': 'openid email profile',
      'code_challenge': codeChallenge(verifier),
      'code_challenge_method': 'S256',
      'state': attempt,
    });
    _browser.redirect(authorize.toString());
  }

  /// Traite le retour de Cognito. La tentative enregistrée est consommée dans tous les cas :
  /// un même retour ne peut être rejoué.
  Future<void> complete(Uri callback) async {
    if (!_enabled) return _publish(const AuthState(error: _notConfigured));
    final expected = _take(_stateKey);
    final verifier = _take(_verifierKey);
    if (isSignedIn) return;
    final params = callback.queryParameters;
    if (params.containsKey('error')) return _publish(const AuthState(error: _refused));
    final code = params['code'];
    final valid =
        expected != null &&
        expected.isNotEmpty &&
        verifier != null &&
        verifier.isNotEmpty &&
        params['state'] == expected &&
        code != null &&
        code.isNotEmpty;
    if (!valid) {
      // Retour déjà consommé (page rechargée) : la session de l'onglet, si elle existe, suffit.
      if ((_browser.read(_refreshKey) ?? '').isNotEmpty && await bearer() != null) return;
      return _publish(const AuthState(error: _unverified));
    }
    final generation = ++_generation;
    await _exchange(
      {
        'grant_type': 'authorization_code',
        'client_id': _config.cognitoClientId,
        'code': code,
        'redirect_uri': _redirectUri,
        'code_verifier': verifier,
      },
      generation: generation,
      failure: _exchangeFailed,
    );
  }

  /// Jeton d'accès valide, renouvelé si nécessaire ; `null` sans session.
  Future<String?> bearer() {
    if (isSignedIn) return Future.value(state.accessToken);
    if (!_enabled) return Future.value(null);
    final refresh = _browser.read(_refreshKey);
    if (refresh == null || refresh.isEmpty) return Future.value(null);
    return _refreshing ??= _exchange(
      {'grant_type': 'refresh_token', 'client_id': _config.cognitoClientId, 'refresh_token': refresh},
      generation: _generation,
      failure: _expired,
      keepRefresh: refresh,
    ).whenComplete(() => _refreshing = null);
  }

  void signOut() {
    _generation++;
    _refreshing = null;
    _publish(const AuthState());
    if (!_enabled) return;
    for (final key in const [_refreshKey, _verifierKey, _stateKey]) {
      _browser.remove(key);
    }
    final logout = Uri.https(_config.cognitoHost, '/logout', {
      'client_id': _config.cognitoClientId,
      'logout_uri': '${_browser.origin}/',
    });
    _browser.redirect(logout.toString());
  }

  String get _redirectUri => '${_browser.origin}$authCallbackPath';

  String? _take(String key) {
    final value = _browser.read(key);
    _browser.remove(key);
    return value;
  }

  Future<String?> _exchange(
    Map<String, String> body, {
    required int generation,
    required String failure,
    String? keepRefresh,
  }) async {
    final Response<Object?> response;
    try {
      response = await ref
          .read(authHttpClientProvider)
          .post<Object?>(
            Uri.https(_config.cognitoHost, '/oauth2/token').toString(),
            data: body,
            options: Options(contentType: Headers.formUrlEncodedContentType, responseType: ResponseType.json),
          );
    } on DioException catch (error) {
      if (generation != _generation) return null;
      final rejected = error.type == DioExceptionType.badResponse;
      if (rejected) _browser.remove(_refreshKey);
      _publish(AuthState(error: rejected ? failure : _unreachable));
      return null;
    }
    if (generation != _generation) return null;
    final data = response.data;
    final access = data is Map<String, dynamic> ? data['access_token'] : null;
    final type = data is Map<String, dynamic> ? data['token_type'] : null;
    if (data is! Map<String, dynamic> ||
        access is! String ||
        access.isEmpty ||
        (type != null && (type is! String || type.toLowerCase() != 'bearer'))) {
      _browser.remove(_refreshKey);
      _publish(AuthState(error: failure));
      return null;
    }
    final refresh = data['refresh_token'] is String ? data['refresh_token'] as String : keepRefresh;
    if (refresh != null && refresh.isNotEmpty) _browser.write(_refreshKey, refresh);
    final seconds = data['expires_in'];
    final lifetime = seconds is int && seconds > 0 ? seconds : 3600;
    final margin = lifetime > 120 ? 60 : 0;
    _publish(
      AuthState(
        accessToken: access,
        expiresAt: ref.read(clockProvider)().add(Duration(seconds: lifetime - margin)),
      ),
    );
    return access;
  }

  void _publish(AuthState next) => state = next;
}

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

/// Client HTTP du seul point de jeton Cognito ; distinct du client de l'API.
final authHttpClientProvider = Provider<Dio>((ref) {
  final dio = Dio(
    BaseOptions(connectTimeout: const Duration(seconds: 10), receiveTimeout: const Duration(seconds: 15)),
  );
  ref.onDispose(dio.close);
  return dio;
});

/// Vrai seulement en mode connecté, avec Cognito configuré, dans un navigateur.
final webSignInAvailableProvider = Provider<bool>(
  (ref) => ref.watch(appConfigProvider).hasCognito && ref.watch(browserSessionProvider).supported,
);
