import 'browser_session.dart';

BrowserSession createBrowserSession() => const _UnsupportedBrowserSession();

class _UnsupportedBrowserSession implements BrowserSession {
  const _UnsupportedBrowserSession();

  @override
  bool get supported => false;

  @override
  String get origin => throw UnsupportedError('La connexion par navigateur est disponible sur le site web.');

  @override
  void redirect(String url) => throw UnsupportedError('La connexion par navigateur est disponible sur le site web.');

  @override
  String? read(String key) => null;

  @override
  void write(String key, String value) {}

  @override
  void remove(String key) {}
}
