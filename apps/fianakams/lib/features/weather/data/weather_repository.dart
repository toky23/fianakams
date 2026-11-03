import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/weather.dart';

class WeatherRepository {
  WeatherRepository(this._source);
  final JsonSource _source;

  Future<WeatherReport> fetch(String organizationId, String farmId, {String? landId}) async => WeatherReport.fromJson(
    await _source.get('/v1/organizations/$organizationId/farms/$farmId/weather', query: {'landId': ?landId}),
  );
}

final weatherRepositoryProvider = Provider<WeatherRepository>(
  (ref) => WeatherRepository(ref.watch(jsonSourceProvider)),
);

@immutable
class WeatherSite {
  const WeatherSite(this.farmId, [this.landId]);
  final String farmId;
  final String? landId;

  @override
  bool operator ==(Object other) => other is WeatherSite && other.farmId == farmId && other.landId == landId;

  @override
  int get hashCode => Object.hash(farmId, landId);
}

final weatherProvider = FutureProvider.family<WeatherReport, WeatherSite>((ref, site) async {
  final organizationId = await currentOrganizationId(ref);
  return ref.watch(weatherRepositoryProvider).fetch(organizationId, site.farmId, landId: site.landId);
});
