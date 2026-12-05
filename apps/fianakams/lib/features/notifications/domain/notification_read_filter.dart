import 'app_notification.dart';

/// Filtre local d'affichage selon l'état de lecture, appliqué à la liste déjà reçue :
/// aucun appel supplémentaire, aucun changement d'ordre ni d'état de lecture.
enum NotificationReadFilter {
  all('Toutes'),
  unread('Non lues'),
  read('Lues');

  const NotificationReadFilter(this.label);
  final String label;

  bool matches(AppNotification notification) => switch (this) {
    all => true,
    unread => !notification.read,
    read => notification.read,
  };

  /// Conserve l'ordre reçu ; « Toutes » renvoie la liste telle quelle.
  List<AppNotification> apply(List<AppNotification> notifications) =>
      this == all ? notifications : notifications.where(matches).toList(growable: false);
}
