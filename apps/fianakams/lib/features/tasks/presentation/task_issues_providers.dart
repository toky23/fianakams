import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../data/task_issues_repository.dart';
import '../domain/task_issue.dart';

typedef TaskIssuesKey = ({String organizationId, String farmId, String taskId, String userId});

/// Vrai uniquement en mode `localApi` pointant vers un serveur local loopback.
final canUseTaskIssuesProvider = Provider<bool>((ref) {
  try {
    final config = ref.watch(appConfigProvider);
    return config.mode == AppMode.localApi && ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl);
  } catch (_) {
    return false;
  }
});

final taskIssuesRepositoryProvider = Provider<TaskIssuesRepository?>((ref) {
  if (!ref.watch(canUseTaskIssuesProvider)) return null;
  return TaskIssuesRepository(ref.watch(apiClientProvider));
});

/// `autoDispose` + clé scopée par `userId` : recharge à chaque ouverture et ne conserve
/// jamais en cache les signalements privés après fermeture ou changement d'identité/rôle.
final taskIssuesProvider = FutureProvider.autoDispose.family<List<TaskIssue>, TaskIssuesKey>((ref, key) async {
  final repo = ref.watch(taskIssuesRepositoryProvider);
  if (repo == null) {
    throw const NotAvailableFailure('Le suivi des signalements n’est disponible qu’en mode API locale.');
  }
  return repo.listForTask(organizationId: key.organizationId, farmId: key.farmId, taskId: key.taskId);
});
