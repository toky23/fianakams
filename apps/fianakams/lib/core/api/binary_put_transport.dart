import 'dart:typed_data';

import 'binary_put_transport_stub.dart' if (dart.library.js_interop) 'binary_put_transport_web.dart';

/// Jeton d'annulation agnostique de plateforme pour interrompre immédiatement une requête HTTP
/// ou un flux binaire en vol lors d'un changement de contexte, d'une fermeture ou d'un dépassement de taille.
class BinaryRequestCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void onCancel(void Function() listener) {
    if (_cancelled) {
      listener();
      return;
    }
    _listeners.add(listener);
  }

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    final copy = List<void Function()>.of(_listeners);
    _listeners.clear();
    for (final listener in copy) {
      listener();
    }
  }
}

/// Transport HTTP dédié au `PUT` binaire vers une URL présignée sur le Web (Fetch API).
///
/// Retourne `null` hors navigateur (VM/mobile/desktop), où [ApiClient] utilise son client Dio
/// dédié avec `followRedirects: false` et `Content-Length` explicite.
typedef BinaryPutTransport =
    Future<void> Function({required Uri url, required Uint8List bytes, required String contentType});

/// Transport HTTP dédié au `GET` binaire depuis une URL présignée sur le Web (Fetch API),
/// avec `redirect: 'error'`, `credentials: 'omit'` (aucun jeton ni cookie transmis) et lecture
/// en flux bornée par [maxBytes] avant accumulation en mémoire.
typedef BinaryGetTransport =
    Future<Uint8List> Function({required Uri url, required int maxBytes, BinaryRequestCancelToken? cancelToken});

BinaryPutTransport? createWebBinaryPutTransport() => createPlatformWebBinaryPutTransport();

BinaryGetTransport? createWebBinaryGetTransport() => createPlatformWebBinaryGetTransport();
