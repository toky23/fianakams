import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/app_config.dart';
import '../domain/local_time.dart';
import '../local/demo_identity.dart';
import '../local/fixture_data.dart';
import '../local/local_backend.dart';
import 'api_client.dart';

/// Lecture des réponses du contrat `contracts/openapi.yaml`, quel que soit le mode :
/// portage local sur le jeu fictif ou API HTTP. Les dépôts n'ont qu'une implémentation.
abstract interface class JsonSource {
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query});

  /// Tous les éléments d'une liste paginée.
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query});
}

class ApiJsonSource implements JsonSource {
  ApiJsonSource(this._api);
  final ApiClient _api;

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) => _api.getJson(path, query: query);

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) =>
      _api.getAllPages(path, query: query);
}

class LocalJsonSource implements JsonSource {
  LocalJsonSource({required this.source, required this.userId, required this.clock});

  final LocalDataSource source;
  final String userId;
  final DateTime Function() clock;

  Future<LocalBackend> _backend() async =>
      LocalBackend(await source.read(), userId: userId, now: clock(), weatherFailure: source.simulation.weatherFailure);

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async =>
      (await _backend()).get(path, query: query ?? const {});

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) async =>
      ((await get(path, query: query))['items'] as List).cast<Map<String, dynamic>>();
}

final jsonSourceProvider = Provider<JsonSource>((ref) {
  return switch (ref.watch(appConfigProvider).mode) {
    AppMode.local => LocalJsonSource(
      source: ref.watch(localDataSourceProvider),
      userId: ref.watch(demoUserProvider),
      clock: ref.watch(clockProvider),
    ),
    AppMode.localApi || AppMode.remote => ApiJsonSource(ref.watch(apiClientProvider)),
  };
});
