import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'browser_session_stub.dart' if (dart.library.js_interop) 'browser_session_web.dart';

/// Accès au navigateur nécessaire à la connexion hébergée : redirection, origine
/// et stockage limité à l'onglet (`sessionStorage`).
abstract interface class BrowserSession {
  /// Faux hors web : Android et iOS n'ont pas encore de connexion.
  bool get supported;

  String get origin;

  void redirect(String url);

  String? read(String key);

  void write(String key, String value);

  void remove(String key);
}

final browserSessionProvider = Provider<BrowserSession>((ref) => createBrowserSession());
