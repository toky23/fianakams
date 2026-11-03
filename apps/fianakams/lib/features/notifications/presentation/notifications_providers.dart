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
