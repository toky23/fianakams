import 'dart:async';

import 'package:dio/dio.dart';
import 'package:fianakams/core/auth/auth_session.dart';
import 'package:fianakams/core/auth/browser_session.dart';
import 'package:fianakams/core/auth/pkce.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/auth_fakes.dart';

void main() {
  group('PKCE', () {
    test('défi S256 conforme à l’exemple de la RFC 7636 (annexe B)', () {
      expect(
        codeChallenge('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
        'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
      );
    });

    test('vérificateur aléatoire base64url de 43 caractères, sans remplissage', () {
      final tokens = {for (var i = 0; i < 20; i++) randomUrlToken()};
      expect(tokens, hasLength(20));
      for (final token in tokens) {
        expect(token, matches(RegExp(r'^[A-Za-z0-9_-]{43}$')));
      }
    });
  });

  late FakeBrowserSession browser;
  late FakeHttpAdapter token;
  late DateTime now;

  ProviderContainer container({AppConfig? config, bool supported = true}) {
    browser = FakeBrowserSession(supported: supported);
    token = FakeHttpAdapter((_) => tokenResponse());
    now = DateTime.utc(2026, 11, 2, 12);
    final c = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(config ?? remoteConfig()),
        browserSessionProvider.overrideWithValue(browser),
        authHttpClientProvider.overrideWithValue(fakeDio(token)),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  AuthController auth(ProviderContainer c) => c.read(authControllerProvider.notifier);

  /// Lance une tentative et renvoie l'adresse d'autorisation, comme le ferait le navigateur.
  Uri start(ProviderContainer c) {
    auth(c).startSignIn();
    return browser.redirects.last;
  }

  Uri callback(Map<String, String> query) => Uri.parse('$fakeOrigin/auth/callback').replace(queryParameters: query);

  group('début de connexion', () {
    test('redirige vers Cognito en Authorization Code + PKCE S256, sans secret', () {
      final c = container();
      final uri = start(c);
      expect(uri.scheme, 'https');
      expect(uri.host, fakeCognitoHost);
      expect(uri.path, '/oauth2/authorize');
      final q = uri.queryParameters;
      expect(q['response_type'], 'code');
      expect(q['client_id'], fakeClientId);
      expect(q['redirect_uri'], '$fakeOrigin/auth/callback');
      expect(q['scope'], 'openid email profile');
      expect(q['code_challenge_method'], 'S256');
      expect(q.keys, isNot(contains('client_secret')));
      final verifier = browser.storage['fianakams.pkce.verifier']!;
      expect(q['code_challenge'], codeChallenge(verifier));
      expect(q['code_challenge'], isNot(verifier));
      expect(q['state'], browser.storage['fianakams.pkce.state']);
      expect(q['state'], isNotEmpty);
      expect(token.requests, isEmpty);
    });

    test('chaque tentative a son propre state et son propre vérificateur', () {
      final c = container();
      final first = start(c).queryParameters;
      final second = start(c).queryParameters;
      expect(second['state'], isNot(first['state']));
      expect(second['code_challenge'], isNot(first['code_challenge']));
    });

    test('sans Cognito configuré : aucun appel, message clair', () {
      final c = container(config: remoteConfig(cognito: false));
      auth(c).startSignIn();
      expect(browser.redirects, isEmpty);
      expect(c.read(authControllerProvider).error, contains('pas configurée'));
      expect(c.read(webSignInAvailableProvider), isFalse);
    });

    test('hors navigateur (Android, iOS) : aucune redirection', () {
      final c = container(supported: false);
      auth(c).startSignIn();
      expect(browser.redirects, isEmpty);
      expect(c.read(authControllerProvider).error, contains('site web'));
      expect(c.read(webSignInAvailableProvider), isFalse);
    });
  });

  group('retour de connexion', () {
    test('échange le code avec le vérificateur de la tentative et ouvre la session', () async {
      final c = container();
      final q = start(c).queryParameters;
      final verifier = browser.storage['fianakams.pkce.verifier'];
      await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));

      expect(token.requests, hasLength(1));
      final request = token.requests.single;
      expect(request.uri.toString(), 'https://$fakeCognitoHost/oauth2/token');
      expect(request.method, 'POST');
      expect(request.contentType, Headers.formUrlEncodedContentType);
      expect(formBody(request), {
        'grant_type': 'authorization_code',
        'client_id': fakeClientId,
        'code': 'code-fictif',
        'redirect_uri': '$fakeOrigin/auth/callback',
        'code_verifier': verifier,
      });

      expect(auth(c).isSignedIn, isTrue);
      expect(await auth(c).bearer(), 'jeton-acces-fictif');
      expect(browser.storage, {'fianakams.refresh': 'jeton-renouvellement-fictif'});
      expect(browser.storage.values, isNot(contains('jeton-acces-fictif')));
    });

    test('un state différent est rejeté sans échange de code', () async {
      final c = container();
      start(c);
      await auth(c).complete(callback({'code': 'code-fictif', 'state': 'state-falsifie'}));
      expect(token.requests, isEmpty);
      expect(auth(c).isSignedIn, isFalse);
      expect(c.read(authControllerProvider).error, contains('pas pu être vérifiée'));
    });

    test('la tentative est consommée : un retour rejoué est rejeté', () async {
      final c = container();
      final q = start(c).queryParameters;
      await auth(c).complete(callback({'code': 'code-fictif', 'state': 'state-falsifie'}));
      await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
      expect(token.requests, isEmpty);
      expect(auth(c).isSignedIn, isFalse);
    });

    test('un retour sans tentative en cours, sans code ou sans state est rejeté', () async {
      final c = container();
      await auth(c).complete(callback({'code': 'code-fictif', 'state': 'quelconque'}));
      expect(c.read(authControllerProvider).error, isNotNull);

      final q = start(c).queryParameters;
      await auth(c).complete(callback({'state': q['state']!}));
      final q2 = start(c).queryParameters;
      await auth(c).complete(callback({'code': '', 'state': q2['state']!}));
      start(c);
      await auth(c).complete(callback({'code': 'code-fictif'}));

      expect(token.requests, isEmpty);
      expect(auth(c).isSignedIn, isFalse);
    });

    test('un refus de Cognito affiche un message fixe, sans reprendre sa description', () async {
      final c = container();
      final q = start(c).queryParameters;
      await auth(c).complete(
        callback({'error': 'access_denied', 'error_description': '<script>alerte</script>', 'state': q['state']!}),
      );
      final error = c.read(authControllerProvider).error!;
      expect(error, contains('refusée'));
      expect(error, isNot(contains('script')));
      expect(error, isNot(contains('access_denied')));
      expect(token.requests, isEmpty);
      expect(browser.storage.keys, isNot(contains('fianakams.pkce.state')));
    });

    test('un échange refusé par Cognito laisse la session fermée', () async {
      final c = container();
      token.respond = (_) => jsonResponse(400, {'error': 'invalid_grant'});
      final q = start(c).queryParameters;
      await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
      expect(auth(c).isSignedIn, isFalse);
      expect(c.read(authControllerProvider).error, contains('a échoué'));
      expect(c.read(authControllerProvider).error, isNot(contains('invalid_grant')));
      expect(browser.storage, isEmpty);
    });

    test('une réponse de jeton incomplète ou d’un autre type est refusée', () async {
      for (final body in <Object>[
        {'token_type': 'Bearer'},
        {'access_token': '', 'token_type': 'Bearer'},
        {'access_token': 'jeton-acces-fictif', 'token_type': 'mac'},
        ['pas', 'un', 'objet'],
      ]) {
        final c = container();
        token.respond = (_) => jsonResponse(200, body);
        final q = start(c).queryParameters;
        await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
        expect(auth(c).isSignedIn, isFalse, reason: '$body');
        expect(c.read(authControllerProvider).error, isNotNull, reason: '$body');
      }
    });

    test('un service de connexion injoignable est signalé comme tel', () async {
      final c = container();
      token.respond = (options) =>
          Future.error(DioException.connectionError(requestOptions: options, reason: 'hors ligne'));
      final q = start(c).queryParameters;
      await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
      expect(auth(c).isSignedIn, isFalse);
      expect(c.read(authControllerProvider).error, contains('injoignable'));
    });
  });

  group('session', () {
    Future<ProviderContainer> signedIn({int expiresIn = 3600}) async {
      final c = container();
      token.respond = (_) => tokenResponse(expiresIn: expiresIn);
      final q = start(c).queryParameters;
      await auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
      expect(auth(c).isSignedIn, isTrue);
      token.requests.clear();
      return c;
    }

    test('le jeton expire avant l’échéance annoncée et se renouvelle une seule fois', () async {
      final c = await signedIn();
      now = now.add(const Duration(seconds: 3540));
      expect(auth(c).isSignedIn, isFalse);

      final renewed = Completer<void>();
      token.respond = (_) async {
        await renewed.future;
        return tokenResponse(access: 'jeton-acces-renouvele', refresh: null);
      };
      final calls = [auth(c).bearer(), auth(c).bearer(), auth(c).bearer()];
      renewed.complete();
      expect(await Future.wait(calls), everyElement('jeton-acces-renouvele'));
      expect(token.requests, hasLength(1));
      expect(formBody(token.requests.single), {
        'grant_type': 'refresh_token',
        'client_id': fakeClientId,
        'refresh_token': 'jeton-renouvellement-fictif',
      });
      expect(browser.storage['fianakams.refresh'], 'jeton-renouvellement-fictif');
    });

    test('un renouvellement refusé ferme la session et oublie le jeton de renouvellement', () async {
      final c = await signedIn();
      now = now.add(const Duration(hours: 2));
      token.respond = (_) => jsonResponse(400, {'error': 'invalid_grant'});
      expect(await auth(c).bearer(), isNull);
      expect(browser.storage, isEmpty);
      expect(c.read(authControllerProvider).error, contains('expiré'));
    });

    test('un renouvellement impossible faute de réseau conserve la session de l’onglet', () async {
      final c = await signedIn();
      now = now.add(const Duration(hours: 2));
      token.respond = (options) => Future.error(DioException.connectionError(requestOptions: options, reason: 'x'));
      expect(await auth(c).bearer(), isNull);
      expect(browser.storage['fianakams.refresh'], 'jeton-renouvellement-fictif');
    });

    test('au rechargement de l’onglet, la session est reprise depuis sessionStorage', () async {
      final c = container();
      browser.storage['fianakams.refresh'] = 'jeton-renouvellement-fictif';
      c.read(authControllerProvider);
      await pumpEventQueue(times: 200);
      expect(auth(c).isSignedIn, isTrue);
      expect(formBody(token.requests.single)['grant_type'], 'refresh_token');
    });

    test('recharger la page de retour reprend la session sans rejouer le code', () async {
      final c = container();
      browser.storage['fianakams.refresh'] = 'jeton-renouvellement-fictif';
      await auth(c).complete(callback({'code': 'code-deja-utilise', 'state': 'ancien'}));
      expect(auth(c).isSignedIn, isTrue);
      expect(token.requests.map((r) => formBody(r)['grant_type']), everyElement('refresh_token'));
    });

    test('la déconnexion vide l’onglet et passe par la déconnexion Cognito', () async {
      final c = await signedIn();
      auth(c).signOut();
      expect(auth(c).isSignedIn, isFalse);
      expect(await auth(c).bearer(), isNull);
      expect(browser.storage, isEmpty);
      final logout = browser.redirects.last;
      expect(logout.host, fakeCognitoHost);
      expect(logout.path, '/logout');
      expect(logout.queryParameters, {'client_id': fakeClientId, 'logout_uri': '$fakeOrigin/'});
      expect(token.requests, isEmpty);
    });

    test('une réponse arrivée après la déconnexion est ignorée', () async {
      final c = container();
      final pending = Completer<void>();
      token.respond = (_) async {
        await pending.future;
        return tokenResponse();
      };
      final q = start(c).queryParameters;
      final completing = auth(c).complete(callback({'code': 'code-fictif', 'state': q['state']!}));
      await pumpEventQueue();
      auth(c).signOut();
      pending.complete();
      await completing;
      expect(auth(c).isSignedIn, isFalse);
      expect(browser.storage, isEmpty);
    });

    test('aucun jeton n’apparaît dans les journaux', () async {
      final logs = <String>[];
      final previous = debugPrint;
      debugPrint = (message, {wrapWidth}) => logs.add(message ?? '');
      addTearDown(() => debugPrint = previous);
      final c = await signedIn(expiresIn: 30);
      now = now.add(const Duration(minutes: 1));
      await auth(c).bearer();
      auth(c).signOut();
      expect(logs.where((line) => line.contains('jeton') || line.contains('code-fictif')), isEmpty);
      expect('${c.read(authControllerProvider)}', isNot(contains('jeton')));
    });
  });

  group('indépendance des modes de démonstration', () {
    for (final config in [
      const AppConfig.local(),
      AppConfig.resolve(
        rawMode: 'local-api',
        rawApiBaseUrl: '',
        rawCognitoHost: fakeCognitoHost,
        rawCognitoClientId: fakeClientId,
        isRelease: false,
      ),
    ]) {
      test('${config.mode.name} : aucune lecture de session ni appel Cognito', () async {
        final c = container(config: config);
        browser.storage['fianakams.refresh'] = 'jeton-renouvellement-fictif';
        browser.reads = 0;
        c.read(authControllerProvider);
        await pumpEventQueue();
        expect(await auth(c).bearer(), isNull);
        await auth(c).complete(callback({'code': 'code-fictif', 'state': 'x'}));
        auth(c).startSignIn();
        auth(c).signOut();
        expect(browser.redirects, isEmpty);
        expect(browser.reads, 0);
        expect(token.requests, isEmpty);
        expect(c.read(webSignInAvailableProvider), isFalse);
      });
    }
  });
}
