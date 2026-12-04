import 'package:dio/dio.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/auth/auth_session.dart';
import 'package:fianakams/core/auth/browser_session.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/auth_fakes.dart';

void main() {
  late FakeBrowserSession browser;
  late FakeHttpAdapter tokenEndpoint;
  late FakeHttpAdapter api;
  late DateTime now;

  ProviderContainer container(AppConfig config) {
    browser = FakeBrowserSession();
    tokenEndpoint = FakeHttpAdapter((_) => tokenResponse());
    api = FakeHttpAdapter((_) => jsonResponse(200, {'status': 'ok'}));
    now = DateTime.utc(2026, 11, 2, 12);
    final c = ProviderContainer(
      overrides: [
        appConfigProvider.overrideWithValue(config),
        browserSessionProvider.overrideWithValue(browser),
        authHttpClientProvider.overrideWithValue(fakeDio(tokenEndpoint)),
        clockProvider.overrideWithValue(() => now),
      ],
    );
    addTearDown(c.dispose);
    return c;
  }

  ApiClient client(ProviderContainer c) => c.read(apiClientProvider)..dio.httpClientAdapter = api;

  Future<void> signIn(ProviderContainer c) async {
    final auth = c.read(authControllerProvider.notifier)..startSignIn();
    final state = browser.redirects.last.queryParameters['state']!;
    await auth.complete(Uri.parse('$fakeOrigin/auth/callback?code=code-fictif&state=$state'));
    expect(auth.isSignedIn, isTrue);
  }

  test('mode connecté : jeton de session en Bearer, jamais d’identité de démonstration', () async {
    final c = container(remoteConfig());
    await signIn(c);
    await client(c).getJson('/v1/me/organizations');
    final headers = api.requests.single.headers;
    expect(api.requests.single.uri.toString(), startsWith(fakeApiUrl));
    expect(headers['authorization'], 'Bearer jeton-acces-fictif');
    expect(headers.keys.map((k) => k.toLowerCase()), isNot(contains(localUserHeader)));
  });

  test('mode connecté sans session : aucune autorisation, et 401 devient une session expirée', () async {
    final c = container(remoteConfig());
    api.respond = (_) => jsonResponse(401, {'code': 'UNAUTHORIZED', 'message': 'non', 'requestId': 'req-1'});
    await expectLater(client(c).getJson('/v1/me/organizations'), throwsA(isA<SessionFailure>()));
    expect(api.requests.single.headers.containsKey('authorization'), isFalse);
    expect(tokenEndpoint.requests, isEmpty);
  });

  test('un jeton expiré est renouvelé avant la requête', () async {
    final c = container(remoteConfig());
    await signIn(c);
    now = now.add(const Duration(hours: 2));
    tokenEndpoint.respond = (_) => tokenResponse(access: 'jeton-acces-renouvele', refresh: null);
    await client(c).getJson('/v1/me/organizations');
    expect(api.requests.single.headers['authorization'], 'Bearer jeton-acces-renouvele');
  });

  test('le jeton n’est jamais envoyé à une autre origine que l’API', () async {
    final c = container(remoteConfig());
    await signIn(c);
    final http = client(c);
    await http.getJson('https://autre.exemple.invalid/v1/health');
    await http.getJson('http://api.exemple.invalid/v1/health');
    await http.getJson('/v1/health');
    expect(api.requests.map((r) => r.headers.containsKey('authorization')), [false, false, true]);
  });

  test('API locale : identité de démonstration, aucun appel Cognito ni Bearer', () async {
    final c = container(
      AppConfig.resolve(
        rawMode: 'local-api',
        rawApiBaseUrl: '',
        rawCognitoHost: fakeCognitoHost,
        rawCognitoClientId: fakeClientId,
        isRelease: false,
      ),
    );
    await client(c).getJson('/v1/me/organizations');
    final headers = api.requests.single.headers;
    expect(headers[localUserHeader], demoUserId);
    expect(headers.containsKey('authorization'), isFalse);
    expect(tokenEndpoint.requests, isEmpty);
    expect(browser.redirects, isEmpty);
  });

  test('mode local : aucun client HTTP', () {
    final c = container(const AppConfig.local());
    expect(() => c.read(apiClientProvider), throwsA(anything));
    expect(api.requests, isEmpty);
  });

  test('l’intercepteur ignore un jeton vide', () async {
    final dio = Dio(BaseOptions(baseUrl: fakeApiUrl))
      ..httpClientAdapter = FakeHttpAdapter((_) => jsonResponse(200, {}))
      ..interceptors.add(BearerTokenInterceptor(apiBaseUrl: Uri.parse(fakeApiUrl), accessToken: () async => ''));
    final response = await dio.get<Object?>('/v1/health');
    expect(response.requestOptions.headers.containsKey('authorization'), isFalse);
  });
}
