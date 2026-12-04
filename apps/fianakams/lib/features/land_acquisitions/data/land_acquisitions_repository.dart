import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/land_acquisition.dart';

/// Filtres serveur de la liste ; `destination` vaut un identifiant de ferme ou `none`.
/// `responsibleUserId` ne restreint que parmi les dossiers déjà visibles de l'utilisateur.
@immutable
class AcquisitionFilter {
  const AcquisitionFilter({this.destination, this.status, this.responsibleUserId});
  final String? destination;
  final AcquisitionStatus? status;
  final String? responsibleUserId;

  Map<String, String> toQuery() => {
    'destination': ?destination,
    'status': ?status?.wire,
    'responsibleUserId': ?responsibleUserId,
  };

  @override
  bool operator ==(Object other) =>
      other is AcquisitionFilter &&
      other.destination == destination &&
      other.status == status &&
      other.responsibleUserId == responsibleUserId;

  @override
  int get hashCode => Object.hash(destination, status, responsibleUserId);
}

class LandAcquisitionsRepository {
  LandAcquisitionsRepository(this._source);
  final JsonSource _source;

  String _base(String organizationId) => '/v1/organizations/$organizationId/land-acquisitions';

  Future<List<LandAcquisitionSummary>> list(String organizationId, AcquisitionFilter filter) async =>
      (await _source.getAll(
        _base(organizationId),
        query: filter.toQuery(),
      )).map(LandAcquisitionSummary.fromJson).toList();

  Future<LandAcquisitionDetail> detail(String organizationId, String acquisitionId) async =>
      LandAcquisitionDetail.fromJson(await _source.get('${_base(organizationId)}/$acquisitionId'));

  /// 403 sans droit financier sur les dossiers fonciers.
  Future<AcquisitionFinancialSummary> financialSummary(String organizationId, String acquisitionId) async =>
      AcquisitionFinancialSummary.fromJson(
        await _source.get('${_base(organizationId)}/$acquisitionId/financial-summary'),
      );
}

final landAcquisitionsRepositoryProvider = Provider<LandAcquisitionsRepository>(
  (ref) => LandAcquisitionsRepository(ref.watch(jsonSourceProvider)),
);

final landAcquisitionsProvider = FutureProvider.family<List<LandAcquisitionSummary>, AcquisitionFilter>((
  ref,
  filter,
) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(landAcquisitionsRepositoryProvider).list(organizationId, filter);
});

final landAcquisitionProvider = FutureProvider.family<LandAcquisitionDetail, String>((ref, id) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(landAcquisitionsRepositoryProvider).detail(organizationId, id);
});

final acquisitionFinancesProvider = FutureProvider.family<AcquisitionFinancialSummary, String>((ref, id) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(landAcquisitionsRepositoryProvider).financialSummary(organizationId, id);
});
