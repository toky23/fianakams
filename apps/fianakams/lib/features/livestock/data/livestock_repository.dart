import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/animal_batch.dart';

class LivestockRepository {
  LivestockRepository(this._source);
  final JsonSource _source;

  Future<List<AnimalBatch>> listBatches(String organizationId, String farmId) async => (await _source.getAll(
    '/v1/organizations/$organizationId/farms/$farmId/animal-batches',
  )).map(AnimalBatch.fromJson).toList();
}

final livestockRepositoryProvider = Provider<LivestockRepository>(
  (ref) => LivestockRepository(ref.watch(jsonSourceProvider)),
);
