import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/farms_repository.dart';
import '../domain/farm.dart';

final myFarmsProvider = FutureProvider<FarmDirectory>((ref) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(farmsRepositoryProvider).listMyFarms(organizationId);
});

/// Choix « Toutes les fermes », proposé seulement avec la permission de consolidation.
const allFarmsSelection = '*';

/// Ferme choisie par l'utilisateur ; `null` = première ferme accessible. Le choix est
/// réinitialisé quand l'identité de démonstration change.
class FarmSelectionController extends Notifier<String?> {
  @override
  String? build() {
    ref.watch(demoUserProvider);
    return null;
  }

  void select(String? farmIdOrAll) => state = farmIdOrAll;
}

final farmSelectionProvider = NotifierProvider<FarmSelectionController, String?>(FarmSelectionController.new);

/// Périmètre effectif des écrans : une ferme, ou toutes les fermes accessibles.
@immutable
class FarmScope {
  const FarmScope._(this.farms, {required this.isAll, required this.canConsolidate});

  final List<MyFarm> farms;
  final bool isAll;
  final bool canConsolidate;

  MyFarm? get single => isAll ? null : farms.single;

  String get label => isAll ? 'Toutes les fermes' : farms.single.farm.name;

  String farmName(String farmId) => farms.where((f) => f.farm.id == farmId).firstOrNull?.farm.name ?? 'Ferme';
}

final farmScopeProvider = FutureProvider<FarmScope>((ref) async {
  final directory = await ref.watch(myFarmsProvider.future);
  if (directory.farms.isEmpty) {
    throw const NotAvailableFailure('Aucune ferme n’est affectée à ce compte.');
  }
  final selection = ref.watch(farmSelectionProvider);
  if (selection == allFarmsSelection && directory.canConsolidate) {
    return FarmScope._(directory.farms, isAll: true, canConsolidate: true);
  }
  final farm = (selection == null ? null : directory.byId(selection)) ?? directory.farms.first;
  return FarmScope._([farm], isAll: false, canConsolidate: directory.canConsolidate);
});

/// Réunit une liste par ferme du périmètre ; chaque ferme est lue une seule fois.
Future<List<T>> collectForScope<T>(
  Ref ref,
  Future<List<T>> Function(String organizationId, String farmId) fetch,
) async {
  final organizationId = await currentOrganizationId(ref);
  final scope = await ref.watch(farmScopeProvider.future);
  final perFarm = await Future.wait([for (final f in scope.farms) fetch(organizationId, f.farm.id)]);
  return [for (final list in perFarm) ...list];
}

final landsProvider = FutureProvider<List<Land>>(
  (ref) => collectForScope(ref, ref.watch(farmsRepositoryProvider).listLands),
);

final consolidatedOverviewProvider = FutureProvider<ConsolidatedOverview>((ref) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(farmsRepositoryProvider).consolidatedOverview(organizationId);
});

final farmLandsProvider = FutureProvider.family<List<Land>, String>((ref, farmId) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(farmsRepositoryProvider).listLands(organizationId, farmId);
});

final farmMembersProvider = FutureProvider.family<List<FarmMember>, String>((ref, farmId) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(farmsRepositoryProvider).listMembers(organizationId, farmId);
});
