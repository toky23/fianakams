import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/app_notification.dart';

class NotificationsRepository {
  NotificationsRepository(this._source);
  final JsonSource _source;

  /// Notifications de l'utilisateur connecté sur ses fermes accessibles, les plus récentes d'abord.
  Future<List<AppNotification>> listNotifications(String organizationId) async => (await _source.getAll(
    '/v1/organizations/$organizationId/notifications',
  )).map(AppNotification.fromJson).toList(growable: false);
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>(
  (ref) => NotificationsRepository(ref.watch(jsonSourceProvider)),
);
