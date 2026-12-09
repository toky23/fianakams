import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/tasks_repository.dart';
import '../domain/task_item.dart';
import '../domain/task_recurrence_preview.dart';

/// Tâches du périmètre, par date prévue puis identifiant (stable entre fermes).
final tasksProvider = FutureProvider<List<TaskItem>>((ref) async {
  final tasks = await collectForScope(ref, ref.watch(tasksRepositoryProvider).listTasks);
  return tasks..sort((a, b) {
    final byDate = a.localDate.compareTo(b.localDate);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });
});

/// Vrai uniquement en mode `local` (données fictives embarquées, sans appel réseau).
final canUseLocalRecurrencePreviewProvider = Provider<bool>((ref) {
  final AppConfig config;
  try {
    config = ref.watch(appConfigProvider);
  } on UnimplementedError {
    return false;
  } on ProviderException catch (error) {
    if (error.exception is UnimplementedError) return false;
    rethrow;
  }
  return config.mode == AppMode.local;
});

typedef TaskRecurrencePreviewRequest = ({String organizationId, String farmId, int year, int anchorDay});

/// Aperçu local en lecture seule d'une série mensuelle ancrée sur un jour du mois (1 à 31) pour une ferme.
///
/// Verrouillé au mode `AppMode.local` avant tout accès au dépôt et invalidé dès que le profil,
/// l'entreprise ou le périmètre de ferme change (`autoDispose` + dépendance au périmètre actif).
final taskRecurrencePreviewProvider = FutureProvider.autoDispose
    .family<TaskRecurrencePreview, TaskRecurrencePreviewRequest>((ref, request) async {
      if (!ref.watch(canUseLocalRecurrencePreviewProvider)) {
        throw const NotAvailableFailure('Aperçu disponible uniquement en mode local.');
      }
      ref.watch(demoUserProvider);
      final organization = await ref.watch(currentOrganizationProvider.future);
      final scope = await ref.watch(farmScopeProvider.future);
      final singleFarm = scope.single;
      if (organization.organization.id != request.organizationId ||
          singleFarm == null ||
          singleFarm.farm.id != request.farmId ||
          !singleFarm.isManager) {
        throw const PermissionFailure();
      }
      return ref
          .watch(tasksRepositoryProvider)
          .previewMonthlyRecurrence(
            request.organizationId,
            request.farmId,
            year: request.year,
            anchorDay: request.anchorDay,
          );
    });
