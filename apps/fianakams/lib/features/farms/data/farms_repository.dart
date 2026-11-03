import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/farm.dart';

class FarmsRepository {
  FarmsRepository(this._source);
  final JsonSource _source;

  String _org(String organizationId) => '/v1/organizations/$organizationId';

  Future<FarmDirectory> listMyFarms(String organizationId) async =>
      FarmDirectory.fromJson(await _source.get('${_org(organizationId)}/farms'));

  Future<List<Land>> listLands(String organizationId, String farmId) async =>
      (await _source.getAll('${_org(organizationId)}/farms/$farmId/lands')).map(Land.fromJson).toList();

  /// Réservé aux responsables de la ferme (403 sinon).
  Future<List<FarmMember>> listMembers(String organizationId, String farmId) async =>
      (await _source.getAll('${_org(organizationId)}/farms/$farmId/members')).map(FarmMember.fromJson).toList();

  Future<ConsolidatedOverview> consolidatedOverview(String organizationId) async =>
      ConsolidatedOverview.fromJson(await _source.get('${_org(organizationId)}/consolidated/overview'));
}

final farmsRepositoryProvider = Provider<FarmsRepository>((ref) => FarmsRepository(ref.watch(jsonSourceProvider)));
