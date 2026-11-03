import 'package:drift/native.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('écrit puis relit des lignes de diagnostic', () async {
    final database = LocalDatabase(NativeDatabase.memory());
    addTearDown(database.close);

    expect(await database.countProbes(), 0);
    await database.writeProbe('a', DateTime.utc(2026, 11, 2));
    await database.writeProbe('b', DateTime.utc(2026, 11, 2));
    expect(await database.countProbes(), 2);
  });
}
