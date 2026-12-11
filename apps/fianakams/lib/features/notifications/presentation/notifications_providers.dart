import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../organization/presentation/organization_providers.dart';
import '../data/notifications_repository.dart';
import '../domain/app_notification.dart';

final notificationsProvider = FutureProvider<List<AppNotification>>((ref) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(notificationsRepositoryProvider).listNotifications(organizationId);
});

final unreadNotificationCountProvider = Provider<int?>((ref) {
  return ref.watch(notificationsProvider).value?.where((n) => !n.read).length;
});

typedef PendingTaskIssueNavigation = ({String organizationId, String farmId, String taskId});

class _PendingTaskIssueNavigationNotifier extends Notifier<PendingTaskIssueNavigation?> {
  @override
  PendingTaskIssueNavigation? build() => null;

  void set(PendingTaskIssueNavigation? value) => state = value;

  void clear() => state = null;
}

/// Cible transitoire en mémoire pour ouvrir directement les signalements d'une tâche
/// après navigation depuis le centre de notifications (toujours revalidée sur le périmètre courant).
final pendingTaskIssueNavigationProvider =
    NotifierProvider<_PendingTaskIssueNavigationNotifier, PendingTaskIssueNavigation?>(
      _PendingTaskIssueNavigationNotifier.new,
    );
