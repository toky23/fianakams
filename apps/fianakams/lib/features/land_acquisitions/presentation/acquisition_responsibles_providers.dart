import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../farms/domain/farm.dart';
import '../../farms/presentation/farm_providers.dart';
import '../data/land_acquisitions_repository.dart';
import '../domain/acquisition_responsibles.dart';

/// Identité courante, seulement quand elle est fiable : le profil choisi en mode local
/// (ou transmis à l'API locale). En mode connecté, aucune session n'est encore disponible
/// côté application : `null`, et « Mes dossiers » n'est pas proposé.
final acquisitionCurrentUserIdProvider = Provider<String?>(
  (ref) => switch (ref.watch(appConfigProvider).mode) {
    AppMode.local || AppMode.localApi => ref.watch(demoUserProvider),
    AppMode.remote => null,
  },
);

/// Choix du filtre par responsable.
///
/// Les noms viennent des seules listes d'équipe que l'utilisateur peut déjà lire (responsable
/// de la ferme) ; les responsables sans nom accessible ne sont pas proposés. Les responsables
/// retenus sont ceux des dossiers déjà visibles : aucun droit n'est élargi.
final acquisitionResponsiblesProvider = FutureProvider<AcquisitionResponsibles>((ref) async {
  final currentUserId = ref.watch(acquisitionCurrentUserIdProvider);
  final visible = await ref.watch(landAcquisitionsProvider(const AcquisitionFilter()).future);
  final farms = await ref.watch(myFarmsProvider.future);
  Future<List<FarmMember>> readMembers(String farmId) async {
    try {
      return await ref.watch(farmMembersProvider(farmId).future);
    } on AppFailure {
      return const []; // liste d'équipe non lisible : ses noms ne sont simplement pas proposés
    }
  }

  final lists = await Future.wait([
    for (final farm in farms.farms.where((f) => f.isManager)) readMembers(farm.farm.id),
  ]);
  final names = <String, String>{};
  for (final list in lists) {
    for (final member in list) {
      names.putIfAbsent(member.userId, () => member.displayName);
    }
  }
  return AcquisitionResponsibles.resolve(
    currentUserId: currentUserId,
    responsibleIds: visible.map((a) => a.responsibleUserId),
    accessibleNames: names,
  );
});
