import 'package:drift/drift.dart';
import 'package:drift_flutter/drift_flutter.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

part 'local_database.g.dart';

/// Table de diagnostic de l'étape 0 : prouve l'écriture et la relecture locales.
/// Le cache métier et l'outbox (étape 4) la remplaceront.
class StorageProbes extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get label => text()();
  DateTimeColumn get createdAt => dateTime()();
}

@DriftDatabase(tables: [StorageProbes])
class LocalDatabase extends _$LocalDatabase {
  LocalDatabase(super.executor);

  @override
  int get schemaVersion => 1;

  Future<int> writeProbe(String label, DateTime now) =>
      into(storageProbes).insert(StorageProbesCompanion.insert(label: label, createdAt: now));

  Future<int> countProbes() async {
    final count = storageProbes.id.count();
    final row = await (selectOnly(storageProbes)..addColumns([count])).getSingle();
    return row.read(count) ?? 0;
  }
}

/// Décrit le moteur de stockage choisi par drift sur le web.
class WebStorageReport {
  WebStorageReport({required this.implementation, required this.missingFeatures});
  final String implementation;
  final List<String> missingFeatures;
}

final webStorageReport = ValueNotifier<WebStorageReport?>(null);

/// Une base par utilisateur et entreprise est prévue à l'étape 4 ; ce nom est réservé à la démo locale.
const localDatabaseName = 'fianakams_local_demo';

LocalDatabase openLocalDatabase({String name = localDatabaseName}) {
  return LocalDatabase(
    driftDatabase(
      name: name,
      web: DriftWebOptions(
        sqlite3Wasm: Uri.parse('sqlite3.wasm'),
        driftWorker: Uri.parse('drift_worker.js'),
        onResult: (result) {
          webStorageReport.value = WebStorageReport(
            implementation: result.chosenImplementation.name,
            missingFeatures: result.missingFeatures.map((f) => f.name).toList(),
          );
        },
      ),
    ),
  );
}

final localDatabaseProvider = Provider<LocalDatabase>((ref) {
  final database = openLocalDatabase();
  ref.onDispose(database.close);
  return database;
});
