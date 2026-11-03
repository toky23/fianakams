import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../farms/presentation/farm_providers.dart';
import '../data/crops_repository.dart';
import '../domain/plot.dart';

final plotsProvider = FutureProvider<List<Plot>>(
  (ref) => collectForScope(ref, ref.watch(cropsRepositoryProvider).listPlots),
);
