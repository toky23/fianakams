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

/// Construit les options Fetch Web pour un `GET` binaire présigné :
/// - `redirect: 'error'` : empêche le navigateur de suivre toute redirection HTTP 3xx ;
/// - `credentials: 'omit'` : n'envoie jamais de cookies ni d'authentification navigateur ;
/// - aucun en-tête d'identité ou Bearer n'est transmis.
web.RequestInit buildWebBinaryGetRequestInit({web.AbortSignal? signal}) => signal == null
    ? web.RequestInit(method: 'GET', mode: 'cors', credentials: 'omit', redirect: 'error')
    : web.RequestInit(method: 'GET', mode: 'cors', credentials: 'omit', redirect: 'error', signal: signal);

BinaryPutTransport? createPlatformWebBinaryPutTransport() => _webFetchPutBinary;

BinaryGetTransport? createPlatformWebBinaryGetTransport() => _webFetchGetBinary;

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

Future<Uint8List> _webFetchGetBinary({
  required Uri url,
  required int maxBytes,
  BinaryRequestCancelToken? cancelToken,
}) async {
  if (cancelToken?.isCancelled ?? false) {
    throw const NetworkFailure();
  }
  final abortController = web.AbortController();
  cancelToken?.onCancel(() => abortController.abort());

  final init = buildWebBinaryGetRequestInit(signal: abortController.signal);
  final web.Response response;
  try {
    response = await web.window.fetch(url.toString().toJS, init).toDart;
  } catch (_) {
    // Fetch rejette par TypeError / AbortError en cas de coupure réseau, annulation ou redirection.
    throw const NetworkFailure();
  }
  if (response.type == 'opaqueredirect' || (response.status >= 300 && response.status < 400)) {
    abortController.abort();
    throw const ServerFailure();
  }
  if (response.status < 200 || response.status >= 300) {
    abortController.abort();
    throw AppFailure.fromApiResponse(response.status, null);
  }

  final rawContentLength = response.headers.get('content-length')?.trim();
  if (rawContentLength != null && rawContentLength.isNotEmpty) {
    final declared = int.tryParse(rawContentLength);
    if (declared == null || declared <= 0 || declared > maxBytes) {
      abortController.abort();
      throw const ServerFailure();
    }
  }

  final body = response.body;
  if (body == null) {
    abortController.abort();
    throw const ServerFailure();
  }

  final reader = body.getReader() as web.ReadableStreamDefaultReader;
  final builder = BytesBuilder(copy: false);
  var totalBytes = 0;

  try {
    while (true) {
      if (cancelToken?.isCancelled ?? false) {
        abortController.abort();
        throw const NetworkFailure();
      }
      final web.ReadableStreamReadResult chunkResult;
      try {
        chunkResult = await reader.read().toDart;
      } catch (_) {
        // Coupure réseau après les en-têtes ou annulation du flux -> toujours un AppFailure.
        abortController.abort();
        throw const NetworkFailure();
      }
      if (chunkResult.done) break;
      final value = chunkResult.value;
      if (value == null) continue;
      final chunk = (value as JSUint8Array).toDart;
      if (chunk.isEmpty) continue;
      if (totalBytes + chunk.length > maxBytes) {
        abortController.abort();
        try {
          await reader.cancel().toDart;
        } catch (_) {}
        throw const ServerFailure();
      }
      builder.add(chunk);
      totalBytes += chunk.length;
    }
  } finally {
    try {
      reader.releaseLock();
    } catch (_) {}
  }

  if (totalBytes == 0) {
    throw const ServerFailure();
  }
  return builder.takeBytes();
}
