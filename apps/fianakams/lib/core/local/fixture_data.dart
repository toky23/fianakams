import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/app_failure.dart';

/// Copie de `fixtures/demo.json` (synchronisée par `scripts/sync-fixtures.mjs`).
const fixtureAssetPath = 'assets/fixtures/demo.json';

/// Jeu de données fictif brut, interprété par `LocalBackend` comme le ferait le serveur.
class FixtureData {
  FixtureData.fromJson(this.json) : notice = json['notice'] as String;

  final Map<String, dynamic> json;
  final String notice;

  List<Map<String, dynamic>> list(String key) => (json[key] as List).cast<Map<String, dynamic>>();
}

final fixtureDataProvider = FutureProvider<FixtureData>((ref) async {
  final raw = await rootBundle.loadString(fixtureAssetPath);
  return FixtureData.fromJson(jsonDecode(raw) as Map<String, dynamic>);
});

/// Réglages de simulation du mode local, pour éprouver les états d'erreur.
class LocalSimulation {
  const LocalSimulation({this.networkFailure = false, this.weatherFailure = false});
  final bool networkFailure;

  /// Le fournisseur météo de démonstration répond en erreur.
  final bool weatherFailure;

  LocalSimulation copyWith({bool? networkFailure, bool? weatherFailure}) => LocalSimulation(
    networkFailure: networkFailure ?? this.networkFailure,
    weatherFailure: weatherFailure ?? this.weatherFailure,
  );
}

class LocalSimulationController extends Notifier<LocalSimulation> {
  @override
  LocalSimulation build() => const LocalSimulation();

  void setNetworkFailure(bool value) => state = state.copyWith(networkFailure: value);
  void setWeatherFailure(bool value) => state = state.copyWith(weatherFailure: value);
}

final localSimulationProvider = NotifierProvider<LocalSimulationController, LocalSimulation>(
  LocalSimulationController.new,
);

/// Latence artificielle rendant visibles les états de chargement.
final localLatencyProvider = Provider<Duration>((ref) => const Duration(milliseconds: 300));

class LocalDataSource {
  LocalDataSource({required this.load, required this.simulation, required this.latency});

  final Future<FixtureData> Function() load;
  final LocalSimulation simulation;
  final Duration latency;

  Future<FixtureData> read() async {
    if (latency > Duration.zero) await Future<void>.delayed(latency);
    if (simulation.networkFailure) throw const NetworkFailure();
    return load();
  }
}

final localDataSourceProvider = Provider<LocalDataSource>((ref) {
  return LocalDataSource(
    load: () => ref.read(fixtureDataProvider.future),
    simulation: ref.watch(localSimulationProvider),
    latency: ref.watch(localLatencyProvider),
  );
});
