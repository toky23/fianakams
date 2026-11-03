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

  static String landAcquisition(String id) => '$landAcquisitions/$id';
}
