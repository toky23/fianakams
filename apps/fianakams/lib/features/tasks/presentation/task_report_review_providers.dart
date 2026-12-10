import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/errors/app_failure.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/task_report_review_repository.dart';
import '../domain/task_report_review.dart';
import 'task_report_drafts_providers.dart';

/// La consultation serveur et la décision du responsable sur les comptes rendus sont
/// actives uniquement en mode `localApi` loopback (jamais en `local` ni en `remote`).
final canReviewTaskReportsProvider = Provider<bool>((ref) => ref.watch(canSyncTaskReportsProvider));

final taskReportReviewRepositoryProvider = Provider<TaskReportReviewRepository?>((ref) {
  if (!ref.watch(canReviewTaskReportsProvider)) return null;
  return TaskReportReviewRepository(ref.watch(apiClientProvider));
});

typedef TaskReportReviewKey = ({String organizationId, String farmId, String taskId});

typedef TaskReportAssigneeKey = ({String organizationId, String farmId, String taskId, String assigneeUserId});

/// Charge le compte rendu serveur d'une tâche pour le responsable autorisé de son périmètre actif.
/// Revalide strictement `(userId, organizationId, farmId, isManager)` avant tout appel réseau.
final taskServerReportProvider = FutureProvider.autoDispose.family<ServerTaskReport?, TaskReportReviewKey>((
  ref,
  key,
) async {
  if (!ref.watch(canReviewTaskReportsProvider)) {
    throw const NotAvailableFailure('Examen des comptes rendus disponible uniquement en mode API locale.');
  }
  final repo = ref.watch(taskReportReviewRepositoryProvider);
  final userId = ref.watch(taskCurrentUserIdProvider);
  if (repo == null || userId == null) {
    throw const PermissionFailure();
  }
  final organization = await ref.watch(currentOrganizationProvider.future);
  final scope = await ref.watch(farmScopeProvider.future);
  final matchingFarm = scope.farms.where((f) => f.farm.id == key.farmId).firstOrNull;
  if (organization.organization.id != key.organizationId || matchingFarm == null || !matchingFarm.isManager) {
    throw const PermissionFailure();
  }
  return repo.getForTask(organizationId: key.organizationId, farmId: key.farmId, taskId: key.taskId);
});

/// Charge le compte rendu serveur (et son éventuel motif de correction) uniquement pour
/// l'employé effectivement assigné à la tâche dans son périmètre actif (`localApi` loopback).
///
/// Retourne `null` si le compte courant n'est pas l'assigné, si le périmètre change, ou si
/// le serveur local est hors ligne (pour ne jamais bloquer la saisie hors connexion).
final taskAssigneeServerReportProvider = FutureProvider.autoDispose.family<ServerTaskReport?, TaskReportAssigneeKey>((
  ref,
  key,
) async {
  if (!ref.watch(canReviewTaskReportsProvider)) return null;
  final repo = ref.watch(taskReportReviewRepositoryProvider);
  final userId = ref.watch(taskCurrentUserIdProvider);
  if (repo == null || userId == null || userId != key.assigneeUserId) return null;

  final organization = await ref.watch(currentOrganizationProvider.future);
  final scope = await ref.watch(farmScopeProvider.future);
  final hasFarm = scope.farms.any((f) => f.farm.id == key.farmId);
  if (organization.organization.id != key.organizationId || !hasFarm) return null;

  try {
    final report = await repo.getForTask(organizationId: key.organizationId, farmId: key.farmId, taskId: key.taskId);
    if (report == null) return null;
    // Double garde de périmètre : ne jamais exposer un rapport d'un autre auteur/ferme/tâche.
    if (report.organizationId != key.organizationId ||
        report.farmId != key.farmId ||
        report.taskId != key.taskId ||
        report.authorUserId != userId) {
      return null;
    }
    return report;
  } on AppFailure {
    return null;
  }
});
