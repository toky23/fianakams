import 'dart:typed_data';

import 'binary_put_transport_stub.dart' if (dart.library.js_interop) 'binary_put_transport_web.dart';

/// Transport HTTP dédié au `PUT` binaire vers une URL présignée sur le Web (Fetch API).
///
/// Retourne `null` hors navigateur (VM/mobile/desktop), où [ApiClient] utilise son client Dio
/// dédié avec `followRedirects: false` et `Content-Length` explicite.
typedef BinaryPutTransport =
    Future<void> Function({required Uri url, required Uint8List bytes, required String contentType});

BinaryPutTransport? createWebBinaryPutTransport() => createPlatformWebBinaryPutTransport();
