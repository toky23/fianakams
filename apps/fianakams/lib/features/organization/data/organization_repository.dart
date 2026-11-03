import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/organization.dart';

class OrganizationRepository {
  OrganizationRepository(this._source);
  final JsonSource _source;

  Future<List<MyOrganization>> listMyOrganizations() async =>
      (await _source.getAll('/v1/me/organizations')).map(MyOrganization.fromJson).toList(growable: false);
}

final organizationRepositoryProvider = Provider<OrganizationRepository>(
  (ref) => OrganizationRepository(ref.watch(jsonSourceProvider)),
);
