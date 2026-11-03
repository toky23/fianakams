import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../farms/presentation/farm_providers.dart';
import '../data/livestock_repository.dart';
import '../domain/animal_batch.dart';

final animalBatchesProvider = FutureProvider<List<AnimalBatch>>(
  (ref) => collectForScope(ref, ref.watch(livestockRepositoryProvider).listBatches),
);
