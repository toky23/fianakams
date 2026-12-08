import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../core/config/app_config.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/storage/local_database.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/fictitious_photo.dart';
import '../data/task_report_drafts_repository.dart';
import '../domain/task_report_draft.dart';

/// Identité courante pour la saisie de brouillon local de compte rendu.
///
/// En mode `local` et `localApi`, suit le profil de démonstration actif.
/// En mode `remote`, retourne `null` tant que l'identifiant du compte n'est pas fourni par le contrat :
/// aucune identité n'est devinée et aucun droit n'est élargi.
final taskCurrentUserIdProvider = Provider<String?>((ref) {
  final AppConfig config;
  try {
    config = ref.watch(appConfigProvider);
  } on UnimplementedError {
    return null;
  } on ProviderException catch (error) {
    if (error.exception is UnimplementedError) return null;
    rethrow;
  }
  return switch (config.mode) {
    AppMode.local || AppMode.localApi => ref.watch(demoUserProvider),
    AppMode.remote => null,
  };
});

final taskPhotoPickerProvider = Provider<TaskPhotoPicker>((ref) => const FictitiousTaskPhotoPicker());

final taskReportDraftsRepositoryProvider = Provider<TaskReportDraftsRepository>(
  (ref) => TaskReportDraftsRepository(ref.watch(localDatabaseProvider)),
);

/// Brouillons locaux du compte actif pour l'entreprise et les fermes du périmètre courant,
/// indexés par identifiant de tâche.
///
/// Vide si aucun utilisateur fiable n'est identifié (mode connecté actuel ou vue sans configuration).
final taskReportDraftsProvider = FutureProvider<Map<String, TaskReportDraft>>((ref) async {
  final userId = ref.watch(taskCurrentUserIdProvider);
  if (userId == null) return const {};
  final organizationId = await currentOrganizationId(ref);
  final scope = await ref.watch(farmScopeProvider.future);
  final farmIds = scope.farms.map((f) => f.farm.id).toSet();
  return ref
      .watch(taskReportDraftsRepositoryProvider)
      .listForScope(organizationId: organizationId, userId: userId, farmIds: farmIds);
});
