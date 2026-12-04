import '../core/auth/auth_session.dart' show authCallbackPath;

abstract final class AppRoutes {
  static const dashboard = '/accueil';
  static const finance = '/finances';
  static const operations = '/exploitation';
  static const tasks = '/taches';
  static const farms = '/fermes';
  static const landAcquisitions = '/acquisitions';
  static const assistant = '/assistant';
  static const notifications = '/notifications';
  static const settings = '/parametres';
  static const signIn = '/connexion';

  /// Adresse de retour enregistrée chez Cognito : ne pas la renommer.
  static const authCallback = authCallbackPath;

  static String landAcquisition(String id) => '$landAcquisitions/$id';
}
