import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderOrFamily;

import '../../../core/errors/app_failure.dart';
import '../data/organization_repository.dart';
import '../domain/organization.dart';

final myOrganizationsProvider = FutureProvider<List<MyOrganization>>(
  (ref) => ref.watch(organizationRepositoryProvider).listMyOrganizations(),
);

/// Entreprise active. Le choix entre plusieurs entreprises arrivera avec l'étape 1.
final currentOrganizationProvider = FutureProvider<MyOrganization>((ref) async {
  final organizations = await ref.watch(myOrganizationsProvider.future);
  if (organizations.isEmpty) {
    throw const NotAvailableFailure('Aucune entreprise n’est accessible avec ce compte.');
  }
  return organizations.first;
});

Future<String> currentOrganizationId(Ref ref) async =>
    (await ref.watch(currentOrganizationProvider.future)).organization.id;

/// Relance la chaîne complète (entreprise puis données dépendantes).
void retryFromOrganization(WidgetRef ref, [ProviderOrFamily? provider]) {
  ref.invalidate(myOrganizationsProvider);
  if (provider != null) ref.invalidate(provider);
}
