import 'package:fianakams/app/app.dart';
import 'package:fianakams/app/router.dart';
import 'package:fianakams/app/routes.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/auth/auth_session.dart';
import 'package:fianakams/core/auth/browser_session.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/auth_fakes.dart';
import '../support/fixtures.dart';

/// Entreprise fictive renvoyée par l'API simulée ; tout le reste répond 404.
final _organizations = {
  'items': [
    {
      'organization': {
        'id': '00000000-0000-4000-8000-00000000f001',
        'name': 'Entreprise fictive (test)',
        'currencyCode': 'XTS',
        'currencyDecimals': 2,
        'timezone': 'Indian/Antananarivo',
        'isFictitious': true,
      },
      'roles': ['admin'],
      'permissions': <String>[],
    },
  ],
  'nextCursor': null,
};

void main() {
  late FakeBrowserSession browser;
  late FakeHttpAdapter tokenEndpoint;
  late FakeHttpAdapter api;

  Future<ProviderContainer> pump(WidgetTester tester, AppConfig config, {bool browserSupported = true}) async {
    await initializeDateFormatting('fr');
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    browser = FakeBrowserSession(supported: browserSupported);
    tokenEndpoint = FakeHttpAdapter((_) => tokenResponse());
    api = FakeHttpAdapter(
      (options) => options.path == '/v1/me/organizations'
          ? jsonResponse(200, _organizations)
          : jsonResponse(404, {'code': 'NOT_FOUND', 'message': 'Introuvable.', 'requestId': 'req-test'}),
    );
    await tester.pumpWidget(
      ProviderScope(
        retry: (retryCount, error) => null,
        overrides: [
          appConfigProvider.overrideWithValue(config),
          browserSessionProvider.overrideWithValue(browser),
          authHttpClientProvider.overrideWithValue(fakeDio(tokenEndpoint)),
          localLatencyProvider.overrideWithValue(Duration.zero),
          fixtureDataProvider.overrideWith((ref) async => testFixtures),
          clockProvider.overrideWithValue(() => fixedNow),
        ],
        child: const FianakamsApp(),
      ),
    );
    await tester.pumpAndSettle();
    final container = ProviderScope.containerOf(tester.element(find.byType(FianakamsApp)));
    if (config.apiBaseUrl != null) container.read(apiClientProvider).dio.httpClientAdapter = api;
    return container;
  }

  Future<void> go(WidgetTester tester, ProviderContainer c, String location) async {
    c.read(routerProvider).go(location);
    await tester.pumpAndSettle();
  }

  String currentLocation(ProviderContainer c) => c.read(routerProvider).state.matchedLocation;

  testWidgets('connexion sur invitation : aucun parcours d’inscription, redirection PKCE', (tester) async {
    await pump(tester, remoteConfig());
    expect(find.text('Connexion sur invitation'), findsOneWidget);
    expect(find.textContaining('Mode local'), findsNothing);
    for (final label in ['S’inscrire', 'S\'inscrire', 'Créer un compte', 'Inscription']) {
      expect(find.widgetWithText(ButtonStyleButton, label), findsNothing);
    }
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pump();
    final authorize = browser.redirects.single;
    expect(authorize.host, fakeCognitoHost);
    expect(authorize.path, '/oauth2/authorize');
    expect(authorize.queryParameters['code_challenge_method'], 'S256');
  });

  testWidgets('retour valide : session ouverte, API appelée avec la session, puis déconnexion', (tester) async {
    final c = await pump(tester, remoteConfig());
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pump();
    final state = browser.redirects.single.queryParameters['state']!;

    await go(tester, c, '${AppRoutes.authCallback}?code=code-fictif&state=$state');
    expect(currentLocation(c), AppRoutes.dashboard);
    expect(find.text('Tableau de bord'), findsWidgets);
    expect(tokenEndpoint.requests, hasLength(1));
    expect(api.requests, isNotEmpty);
    for (final request in api.requests) {
      expect(request.headers['authorization'], 'Bearer jeton-acces-fictif', reason: request.path);
    }

    await go(tester, c, AppRoutes.settings);
    expect(find.text('Entreprise fictive (test)'), findsWidgets);
    expect(find.text('Profil de démonstration'), findsNothing);
    await tester.tap(find.byKey(const Key('sign-out')));
    await tester.pumpAndSettle();
    expect(browser.redirects.last.path, '/logout');
    expect(browser.storage, isEmpty);
    expect(currentLocation(c), AppRoutes.signIn);
    expect(find.text('Connexion sur invitation'), findsOneWidget);
  });

  testWidgets('retour falsifié : rejeté, aucune donnée accessible', (tester) async {
    final c = await pump(tester, remoteConfig());
    await tester.tap(find.byKey(const Key('sign-in')));
    await tester.pump();

    await go(tester, c, '${AppRoutes.authCallback}?code=code-fictif&state=falsifie');
    expect(find.byKey(const Key('auth-callback-error')), findsOneWidget);
    expect(tokenEndpoint.requests, isEmpty);
    expect(api.requests, isEmpty);

    await go(tester, c, AppRoutes.finance);
    expect(currentLocation(c), AppRoutes.signIn);
    expect(api.requests, isEmpty);
  });

  testWidgets('refus Cognito : message fixe, retour à la connexion', (tester) async {
    final c = await pump(tester, remoteConfig());
    await go(tester, c, '${AppRoutes.authCallback}?error=access_denied&error_description=texte%20hostile');
    expect(find.textContaining('texte hostile'), findsNothing);
    expect(find.textContaining('refusée'), findsOneWidget);
    await tester.tap(find.text('Réessayer'));
    await tester.pumpAndSettle();
    expect(currentLocation(c), AppRoutes.signIn);
  });

  testWidgets('hors navigateur (mobile) : connexion fermée, route de retour absente', (tester) async {
    final c = await pump(tester, remoteConfig(), browserSupported: false);
    expect(find.text('Connexion pas encore disponible'), findsOneWidget);
    await go(tester, c, '${AppRoutes.authCallback}?code=code-fictif&state=x');
    expect(currentLocation(c), AppRoutes.signIn);
    expect(tokenEndpoint.requests, isEmpty);
    expect(browser.redirects, isEmpty);
  });

  testWidgets('mode connecté sans Cognito : écran d’attente inchangé', (tester) async {
    final c = await pump(tester, remoteConfig(cognito: false));
    expect(find.text('Connexion pas encore disponible'), findsOneWidget);
    expect(find.byKey(const Key('sign-in')), findsNothing);
    await go(tester, c, '${AppRoutes.authCallback}?code=code-fictif&state=x');
    expect(currentLocation(c), AppRoutes.signIn);
  });

  testWidgets('mode démo : aucune session lue, route de retour inconnue, données fictives intactes', (tester) async {
    final c = await pump(tester, const AppConfig.local());
    expect(find.textContaining('Mode local — données fictives'), findsOneWidget);
    await go(tester, c, '${AppRoutes.authCallback}?code=code-fictif&state=x');
    expect(find.text('Page introuvable'), findsOneWidget);
    await go(tester, c, AppRoutes.settings);
    expect(find.byKey(const Key('sign-out')), findsNothing);
    expect(find.text('Profil de démonstration'), findsOneWidget);
    expect(browser.reads, 0);
    expect(browser.redirects, isEmpty);
    expect(tokenEndpoint.requests, isEmpty);
  });
}
