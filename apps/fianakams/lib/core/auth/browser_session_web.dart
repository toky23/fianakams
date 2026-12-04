import 'package:web/web.dart' as web;

import 'browser_session.dart';

BrowserSession createBrowserSession() => const _WebBrowserSession();

class _WebBrowserSession implements BrowserSession {
  const _WebBrowserSession();

  @override
  bool get supported => true;

  @override
  String get origin => web.window.location.origin;

  @override
  void redirect(String url) => web.window.location.assign(url);

  @override
  String? read(String key) => web.window.sessionStorage.getItem(key);

  @override
  void write(String key, String value) => web.window.sessionStorage.setItem(key, value);

  @override
  void remove(String key) => web.window.sessionStorage.removeItem(key);
}
