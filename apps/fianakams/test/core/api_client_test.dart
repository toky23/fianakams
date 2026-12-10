import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:fianakams/core/api/api_client.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:flutter_test/flutter_test.dart';

typedef _Responder = ResponseBody Function(RequestOptions options);

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);
  final _Responder respond;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(int status, Object body) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

(ApiClient, _FakeAdapter) _client(_Responder respond) {
  final adapter = _FakeAdapter(respond);
  final dio = Dio(BaseOptions(baseUrl: 'http://localhost:3000'))..httpClientAdapter = adapter;
  return (ApiClient(dio), adapter);
}

void main() {
  test('parcourt toutes les pages jusqu’à un curseur nul', () async {
    final (client, adapter) = _client((options) {
      final cursor = options.queryParameters['cursor'];
      return cursor == null
          ? _json(200, {
              'items': [
                {'id': 'a'},
              ],
              'nextCursor': 'c1',
            })
          : _json(200, {
              'items': [
                {'id': 'b'},
              ],
              'nextCursor': null,
            });
    });
    final items = await client.getAllPages('/v1/organizations/x/plots');
    expect(items.map((i) => i['id']), ['a', 'b']);
    expect(adapter.requests, hasLength(2));
    expect(adapter.requests.first.queryParameters.containsKey('cursor'), isFalse);
    expect(adapter.requests.last.queryParameters['cursor'], 'c1');
  });

  test('convertit une erreur du contrat en échec typé avec sa référence', () async {
    final (client, _) = _client(
      (options) =>
          _json(404, {'code': 'NOT_FOUND', 'message': 'Élément introuvable ou inaccessible.', 'requestId': 'req-42'}),
    );
    await expectLater(
      client.getJson('/v1/organizations/x/plots'),
      throwsA(isA<NotFoundFailure>().having((f) => f.requestId, 'requestId', 'req-42')),
    );
  });

  test('une erreur de connexion devient un échec réseau réessayable', () async {
    final (client, _) = _client(
      (options) => throw DioException.connectionError(requestOptions: options, reason: 'refusée'),
    );
    await expectLater(
      client.getJson('/v1/health'),
      throwsA(isA<NetworkFailure>().having((f) => f.retryable, 'retryable', isTrue)),
    );
  });

  test('une réponse qui n’est pas un objet JSON est une erreur serveur', () async {
    final (client, _) = _client((options) => _json(200, [1, 2, 3]));
    await expectLater(client.getJson('/v1/health'), throwsA(isA<ServerFailure>()));
  });

  test('postJson envoie le corps JSON et les en-têtes (ex. Idempotency-Key)', () async {
    final (client, adapter) = _client((options) => _json(201, {'id': 'rep-1'}));
    final result = await client.postJson(
      '/v1/organizations/o/farms/f/tasks/t/reports',
      headers: {'Idempotency-Key': 'key-123'},
      body: {'comment': 'OK'},
    );
    expect(result['id'], 'rep-1');
    expect(adapter.requests.single.method, 'POST');
    expect(adapter.requests.single.headers['Idempotency-Key'], 'key-123');
  });

  test('putBinary n’envoie ni jeton Bearer ni identité locale vers l’URL présignée', () async {
    final binaryAdapter = _FakeAdapter((options) => ResponseBody.fromString('', 200));
    final apiDio = Dio(BaseOptions(baseUrl: 'http://localhost:3000', headers: {'x-fianakams-local-user': 'u1'}));
    final binaryDio = Dio()..httpClientAdapter = binaryAdapter;
    final client = ApiClient(apiDio, binaryDio: binaryDio);

    await client.putBinary(
      Uri.parse('http://127.0.0.1:4100/objects/org/a/farms/b/tasks/c/attachments/d?sig=test'),
      bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
      headers: {
        'content-type': 'image/png',
        'content-length': '4',
        'authorization': 'Bearer fuite',
        'x-injected': 'interdit',
      },
      omitContentLength: false,
    );

    expect(binaryAdapter.requests, hasLength(1));
    final request = binaryAdapter.requests.single;
    final sentHeaders = request.headers.map((k, v) => MapEntry(k.toLowerCase(), v));
    expect(sentHeaders.containsKey('authorization'), isFalse);
    expect(sentHeaders.containsKey('x-fianakams-local-user'), isFalse);
    expect(sentHeaders.containsKey('x-injected'), isFalse);
    expect(sentHeaders['content-type'], 'image/png');
    expect(sentHeaders['content-length'], '4');
    expect(request.followRedirects, isFalse);
    expect(request.maxRedirects, 0);
  });

  test('putBinary supporte Content-Length calculé par le navigateur (omitContentLength: true)', () async {
    final preparedWeb = ApiClient.buildBinaryUploadHeaders(
      rawHeaders: {'content-type': 'image/png', 'content-length': '4', 'x-extra': 'ignored'},
      byteLength: 4,
      omitContentLength: true,
    );
    expect(preparedWeb.contentType, 'image/png');
    expect(preparedWeb.headers.containsKey('content-length'), isFalse);
    expect(preparedWeb.headers.containsKey('x-extra'), isFalse);

    final preparedNative = ApiClient.buildBinaryUploadHeaders(
      rawHeaders: {'content-type': 'image/png'},
      byteLength: 4,
      omitContentLength: false,
    );
    expect(preparedNative.headers['content-length'], '4');

    // Accepte aussi un appel PUT sans content-length dans les en-têtes signés (calculé par le navigateur).
    final binaryAdapter = _FakeAdapter((options) => ResponseBody.fromString('', 200));
    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'));
    final binaryDio = Dio()..httpClientAdapter = binaryAdapter;
    final client = ApiClient(apiDio, binaryDio: binaryDio);

    await client.putBinary(
      Uri.parse('http://127.0.0.1:4100/objects/org/a/farms/b/tasks/c/attachments/d'),
      bytes: Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]),
      headers: {'content-type': 'image/png'},
      omitContentLength: true,
    );
    expect(binaryAdapter.requests, hasLength(1));
  });

  test('putBinary rejette les origines, schémas, userInfo, fragments, redirections et en-têtes invalides', () async {
    final binaryAdapter = _FakeAdapter(
      (options) => ResponseBody.fromString(
        '',
        302,
        headers: {
          'location': ['/autre'],
        },
      ),
    );
    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'));
    final binaryDio = Dio()..httpClientAdapter = binaryAdapter;
    final client = ApiClient(apiDio, binaryDio: binaryDio);
    final payload = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
    final validHeaders = {'content-type': 'image/png', 'content-length': '4'};

    for (final invalidUri in [
      Uri.parse('https://externe.exemple.invalid/objects/a'),
      Uri.parse('http://192.168.1.42:4100/objects/a'),
      Uri.parse('https://127.0.0.1:4100/objects/a'),
      Uri.parse('file:///tmp/photo.png'),
      Uri.parse('http://user:pass@127.0.0.1:4100/objects/a'),
      Uri.parse('http://127.0.0.1:4100/objects/a#frag'),
    ]) {
      await expectLater(
        client.putBinary(invalidUri, bytes: payload, headers: validHeaders),
        throwsA(isA<ServerFailure>()),
      );
    }
    expect(binaryAdapter.requests, isEmpty);

    // Content-Type interdit ou Content-Length incohérent refusés avant envoi.
    await expectLater(
      client.putBinary(
        Uri.parse('http://127.0.0.1:4100/objects/a'),
        bytes: payload,
        headers: {'content-type': 'text/html', 'content-length': '4'},
      ),
      throwsA(isA<ServerFailure>()),
    );
    await expectLater(
      client.putBinary(
        Uri.parse('http://127.0.0.1:4100/objects/a'),
        bytes: payload,
        headers: {'content-type': 'image/png', 'content-length': '999'},
      ),
      throwsA(isA<ServerFailure>()),
    );
    expect(binaryAdapter.requests, isEmpty);

    // Sur VM/natif, une redirection HTTP 302 est rejetée (validateStatus 2xx et followRedirects: false).
    await expectLater(
      client.putBinary(Uri.parse('http://127.0.0.1:4100/objects/a'), bytes: payload, headers: validHeaders),
      throwsA(isA<AppFailure>()),
    );
    expect(binaryAdapter.requests, hasLength(1));
    expect(binaryAdapter.requests.single.followRedirects, isFalse);

    // Le lot local-api refuse tout hôte d'API non loopback, même en même origine.
    expect(ApiClient.isAllowedLocalApiBaseUrl(Uri.parse('http://127.0.0.1:3000')), isTrue);
    expect(ApiClient.isAllowedLocalApiBaseUrl(Uri.parse('http://localhost:3000')), isTrue);
    expect(ApiClient.isAllowedLocalApiBaseUrl(Uri.parse('https://127.0.0.1:3000')), isFalse);
    expect(ApiClient.isAllowedLocalApiBaseUrl(Uri.parse('http://192.168.1.50:3000')), isFalse);
    expect(ApiClient.isAllowedLocalApiBaseUrl(Uri.parse('https://api.exemple.org')), isFalse);

    expect(
      ApiClient.isAllowedUploadUri(
        uploadUri: Uri.parse('https://api.exemple.org/objects/a'),
        apiBaseUrl: Uri.parse('https://api.exemple.org'),
      ),
      isFalse,
    );
    expect(
      ApiClient.isAllowedUploadUri(
        uploadUri: Uri.parse('http://192.168.1.50:4100/objects/a'),
        apiBaseUrl: Uri.parse('http://192.168.1.50:3000'),
      ),
      isFalse,
    );
    expect(
      ApiClient.isAllowedUploadUri(uploadUri: Uri.parse('http://127.0.0.1:4100/objects/a'), apiBaseUrl: null),
      isFalse,
    );
  });

  test('putBinary délègue au transport Web Fetch (sans toucher Dio XHR) lorsqu’il est actif', () async {
    final binaryAdapter = _FakeAdapter((options) => ResponseBody.fromString('', 200));
    final apiDio = Dio(BaseOptions(baseUrl: 'http://127.0.0.1:3000'));
    final binaryDio = Dio()..httpClientAdapter = binaryAdapter;
    Uri? capturedUrl;
    String? capturedContentType;
    Uint8List? capturedBytes;

    final client = ApiClient(
      apiDio,
      binaryDio: binaryDio,
      webBinaryPut: ({required Uri url, required Uint8List bytes, required String contentType}) async {
        capturedUrl = url;
        capturedBytes = bytes;
        capturedContentType = contentType;
      },
    );

    final payload = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47]);
    final target = Uri.parse('http://127.0.0.1:4100/objects/org/a/farms/b/tasks/c/attachments/d');
    await client.putBinary(
      target,
      bytes: payload,
      headers: {'content-type': 'image/png', 'authorization': 'Bearer interdit'},
    );

    expect(binaryAdapter.requests, isEmpty);
    expect(capturedUrl, target);
    expect(capturedContentType, 'image/png');
    expect(capturedBytes, payload);
  });
}
