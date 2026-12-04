import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fianakams/core/auth/browser_session.dart';
import 'package:fianakams/core/config/app_config.dart';

/// Valeurs fictives : aucun domaine ni client réel.
const fakeOrigin = 'https://app.exemple.invalid';
const fakeCognitoHost = 'connexion.exemple.invalid';
const fakeClientId = 'clientfictif123';
const fakeApiUrl = 'https://api.exemple.invalid';

AppConfig remoteConfig({bool cognito = true}) => AppConfig.resolve(
  rawMode: 'remote',
  rawApiBaseUrl: fakeApiUrl,
  rawCognitoHost: cognito ? fakeCognitoHost : '',
  rawCognitoClientId: cognito ? fakeClientId : '',
  isRelease: false,
);

/// Navigateur en mémoire : `sessionStorage` et redirections enregistrées.
class FakeBrowserSession implements BrowserSession {
  FakeBrowserSession({this.supported = true});

  @override
  final bool supported;

  final storage = <String, String>{};
  final redirects = <Uri>[];
  int reads = 0;

  @override
  String get origin => fakeOrigin;

  @override
  void redirect(String url) => redirects.add(Uri.parse(url));

  @override
  String? read(String key) {
    reads++;
    return storage[key];
  }

  @override
  void write(String key, String value) => storage[key] = value;

  @override
  void remove(String key) => storage.remove(key);
}

typedef FakeResponder = Future<ResponseBody> Function(RequestOptions options);

/// Point de jeton simulé : enregistre chaque requête et répond selon [respond].
class FakeHttpAdapter implements HttpClientAdapter {
  FakeHttpAdapter(this.respond);

  FakeResponder respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

Future<ResponseBody> jsonResponse(int status, Object body) async => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Future<ResponseBody> tokenResponse({
  String access = 'jeton-acces-fictif',
  String? refresh = 'jeton-renouvellement-fictif',
  int expiresIn = 3600,
}) => jsonResponse(200, {
  'access_token': access,
  'id_token': 'jeton-identite-fictif',
  'refresh_token': ?refresh,
  'token_type': 'Bearer',
  'expires_in': expiresIn,
});

Dio fakeDio(FakeHttpAdapter adapter) => Dio()..httpClientAdapter = adapter;

/// Corps `application/x-www-form-urlencoded` envoyé au point de jeton.
Map<String, String> formBody(RequestOptions options) => Map<String, String>.from(options.data as Map);
