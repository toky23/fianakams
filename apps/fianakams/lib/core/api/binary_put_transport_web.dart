import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import '../errors/app_failure.dart';
import 'binary_put_transport.dart';

/// Construit les options Fetch Web pour un `PUT` binaire présigné :
/// - `redirect: 'error'` : empêche le navigateur de suivre toute redirection HTTP 3xx
///   (contrairement à XMLHttpRequest/Dio Web qui ignore `followRedirects: false`) ;
/// - `credentials: 'omit'` : n'envoie jamais de cookies ni d'authentification navigateur ;
/// - seul `content-type` est transmis (`Content-Length` est calculé automatiquement par le navigateur).
web.RequestInit buildWebBinaryPutRequestInit({required Uint8List bytes, required String contentType}) {
  final headers = web.Headers();
  headers.append('content-type', contentType);
  return web.RequestInit(
    method: 'PUT',
    mode: 'cors',
    credentials: 'omit',
    redirect: 'error',
    headers: headers,
    body: bytes.toJS,
  );
}

BinaryPutTransport? createPlatformWebBinaryPutTransport() => _webFetchPutBinary;

Future<void> _webFetchPutBinary({required Uri url, required Uint8List bytes, required String contentType}) async {
  final init = buildWebBinaryPutRequestInit(bytes: bytes, contentType: contentType);
  final web.Response response;
  try {
    response = await web.window.fetch(url.toString().toJS, init).toDart;
  } catch (_) {
    // Fetch rejette par TypeError en cas de coupure réseau ou de redirection (redirect: 'error').
    throw const NetworkFailure();
  }
  if (response.type == 'opaqueredirect' || (response.status >= 300 && response.status < 400)) {
    throw const ServerFailure();
  }
  if (response.status < 200 || response.status >= 300) {
    throw AppFailure.fromApiResponse(response.status, null);
  }
}
