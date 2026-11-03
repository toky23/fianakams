import 'dart:io';

import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/features/organization/domain/organization.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';

void main() {
  test('l’asset Flutter est identique à fixtures/demo.json', () {
    final asset = File(fixtureAssetPath).readAsBytesSync();
    final source = File('../../fixtures/demo.json').readAsBytesSync();
    expect(asset, source, reason: 'Exécuter `node scripts/sync-fixtures.mjs` à la racine.');
  });

  test('l’utilisateur fictif ne voit que son entreprise, fictive et sans devise réelle', () {
    final organizations = items(backendFor(adminA).get('/v1/me/organizations')).map(MyOrganization.fromJson);
    expect(organizations, hasLength(1));
    final organization = organizations.single.organization;
    expect(organization.isFictitious, isTrue);
    expect(organization.currencyCode, 'XTS');
    expect(organizations.single.can(OrganizationPermission.farmsConsolidated), isTrue);
  });
}
