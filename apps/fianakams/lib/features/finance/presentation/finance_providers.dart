import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/finance_repository.dart';
import '../domain/cash_account.dart';

/// Comptes du périmètre choisi : chaque compte n'apparaît qu'une fois, même en vue consolidée.
final cashAccountsProvider = FutureProvider<List<CashAccount>>((ref) async {
  final organization = await ref.watch(currentOrganizationProvider.future);
  final scope = await ref.watch(farmScopeProvider.future);
  return ref.watch(financeRepositoryProvider).listCashAccounts(organization, scope.farms);
});
