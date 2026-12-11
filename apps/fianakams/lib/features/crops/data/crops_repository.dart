import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/api_client.dart';
import '../../../core/api/json_source.dart';
import '../../../core/config/app_config.dart';
import '../../../core/errors/app_failure.dart';
import '../domain/crop_cycle.dart';
import '../domain/plot.dart';

class CropsRepository {
  CropsRepository(this._source, {ApiClient? localApiClient}) : _localApiClient = localApiClient;
  final JsonSource _source;
  final ApiClient? _localApiClient;

  Future<List<Plot>> listPlots(String organizationId, String farmId) async =>
      (await _source.getAll('/v1/organizations/$organizationId/farms/$farmId/plots')).map(Plot.fromJson).toList();

  Future<List<CropCycle>> listPlotCycles({
    required String organizationId,
    required String farmId,
    required String plotId,
  }) async => (await _source.getAll(
    '/v1/organizations/$organizationId/farms/$farmId/plots/$plotId/cycles',
  )).map(CropCycle.fromJson).toList(growable: false);

  Future<CropCycle> openPlotCycle({
    required String organizationId,
    required String farmId,
    required String plotId,
    required String idempotencyKey,
    required String species,
    required String variety,
    required String plannedStartDate,
    String? actualStartDate,
    String? plannedEndDate,
  }) async {
    final api = _localApiClient;
    if (api == null) {
      throw const NotAvailableFailure('L’ouverture d’un cycle cultural est disponible en API locale.');
    }
    final json = await api.postJson(
      '/v1/organizations/$organizationId/farms/$farmId/plots/$plotId/cycles',
      body: {
        'species': species.trim(),
        'variety': variety.trim(),
        'plannedStartDate': plannedStartDate,
        'actualStartDate': actualStartDate,
        'plannedEndDate': plannedEndDate,
      },
      headers: {'Idempotency-Key': idempotencyKey},
    );
    return CropCycle.fromJson(json);
  }

  Future<CropCycle> closePlotCycle({
    required String organizationId,
    required String farmId,
    required String plotId,
    required String cycleId,
    required String idempotencyKey,
    required String actualEndDate,
  }) async {
    final api = _localApiClient;
    if (api == null) {
      throw const NotAvailableFailure('La clôture d’un cycle cultural est disponible en API locale.');
    }
    final json = await api.postJson(
      '/v1/organizations/$organizationId/farms/$farmId/plots/$plotId/cycles/$cycleId/close',
      body: {'actualEndDate': actualEndDate},
      headers: {'Idempotency-Key': idempotencyKey},
    );
    return CropCycle.fromJson(json);
  }
}

final cropsRepositoryProvider = Provider<CropsRepository>((ref) {
  ApiClient? localApiClient;
  try {
    final config = ref.watch(appConfigProvider);
    if (config.mode == AppMode.localApi && ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl)) {
      localApiClient = ref.watch(apiClientProvider);
    }
  } catch (_) {
    localApiClient = null;
  }
  return CropsRepository(ref.watch(jsonSourceProvider), localApiClient: localApiClient);
});
