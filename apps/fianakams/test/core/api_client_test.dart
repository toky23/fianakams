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
}
