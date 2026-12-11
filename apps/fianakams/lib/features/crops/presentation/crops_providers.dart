import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../farms/presentation/farm_providers.dart';
import '../data/crops_repository.dart';
import '../domain/crop_cycle.dart';
import '../domain/plot.dart';

typedef PlotCyclesKey = ({String organizationId, String farmId, String plotId});

final plotsProvider = FutureProvider<List<Plot>>(
  (ref) => collectForScope(ref, ref.watch(cropsRepositoryProvider).listPlots),
);

/// L'accès à l'historique des cycles est proposé en mode démo (`local`) et en API locale loopback,
/// mais jamais en mode connecté AWS tant que les routes cycles renvoient 501.
final canViewCropCyclesProvider = Provider<bool>((ref) {
  try {
    final config = ref.watch(appConfigProvider);
    if (config.mode == AppMode.local) return true;
    return config.mode == AppMode.localApi && ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl);
  } catch (_) {
    return false;
  }
});

final canManageCropCyclesProvider = Provider<bool>((ref) {
  try {
    final config = ref.watch(appConfigProvider);
    return config.mode == AppMode.localApi && ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl);
  } catch (_) {
    return false;
  }
});

final plotCyclesProvider = FutureProvider.family<List<CropCycle>, PlotCyclesKey>((ref, key) async {
  return ref
      .watch(cropsRepositoryProvider)
      .listPlotCycles(organizationId: key.organizationId, farmId: key.farmId, plotId: key.plotId);
});
