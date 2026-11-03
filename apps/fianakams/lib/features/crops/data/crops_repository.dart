import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/plot.dart';

class CropsRepository {
  CropsRepository(this._source);
  final JsonSource _source;

  Future<List<Plot>> listPlots(String organizationId, String farmId) async =>
      (await _source.getAll('/v1/organizations/$organizationId/farms/$farmId/plots')).map(Plot.fromJson).toList();
}

final cropsRepositoryProvider = Provider<CropsRepository>((ref) => CropsRepository(ref.watch(jsonSourceProvider)));
