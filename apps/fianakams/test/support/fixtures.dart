import 'dart:convert';
import 'dart:io';

import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/local/local_backend.dart';

/// Lecture synchrone : `rootBundle` ferait une vraie E/S que l'horloge simulée n'attend pas.
final testFixtures = FixtureData.fromJson(
  jsonDecode(File(fixtureAssetPath).readAsStringSync()) as Map<String, dynamic>,
);

/// Instant figé des tests, identique à `FIXED_NOW` côté backend.
final fixedNow = DateTime.utc(2026, 11, 2, 12);

String demoId(String suffix) => '00000000-0000-4000-8000-${suffix.padLeft(12, '0')}';

final orgA = demoId('1');
final orgB = demoId('2');
final adminA = demoId('101');
final memberA = demoId('102');
final employeeHt = demoId('103');
final managerHtCe = demoId('104');
final employeeCe = demoId('105');
final adminB = demoId('201');
final farmHt = demoId('1001');
final farmCe = demoId('1002');
final farmSo = demoId('1003');
final farmB = demoId('1009');
final landCeRemote = demoId('1103');

LocalBackend backendFor(String userId, {bool weatherFailure = false}) =>
    LocalBackend(testFixtures, userId: userId, now: fixedNow, weatherFailure: weatherFailure);

List<Map<String, dynamic>> items(Map<String, dynamic> page) => (page['items'] as List).cast<Map<String, dynamic>>();
