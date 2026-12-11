import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/json_source.dart';
import '../../../core/config/app_config.dart';
import '../domain/app_notification.dart';

class NotificationsRepository {
  NotificationsRepository(this._source, {ApiClient? localApiClient}) : _localApiClient = localApiClient;
  final JsonSource _source;
  final ApiClient? _localApiClient;

  /// Notifications de l'utilisateur connecté sur ses fermes accessibles, les plus récentes d'abord.
  Future<List<AppNotification>> listNotifications(String organizationId) async => (await _source.getAll(
    '/v1/organizations/$organizationId/notifications',
  )).map(AppNotification.fromJson).toList(growable: false);

  /// Marque une notification comme lue via l'API locale (inactif en mode démo purement local).
  Future<AppNotification?> markAsRead({required String organizationId, required String notificationId}) async {
    final api = _localApiClient;
    if (api == null) return null;
    final json = await api.postJson('/v1/organizations/$organizationId/notifications/$notificationId/read');
    return AppNotification.fromJson(json);
  }
}

final notificationsRepositoryProvider = Provider<NotificationsRepository>((ref) {
  ApiClient? localApiClient;
  try {
    final config = ref.watch(appConfigProvider);
    if (config.mode == AppMode.localApi && ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl)) {
      localApiClient = ref.watch(apiClientProvider);
    }
  } catch (_) {
    localApiClient = null;
  }
  return NotificationsRepository(ref.watch(jsonSourceProvider), localApiClient: localApiClient);
});
