import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../../../core/errors/app_failure.dart';
import '../../farms/domain/farm.dart';
import '../../organization/domain/organization.dart';
import '../domain/cash_account.dart';

abstract interface class FinanceRepository {
  /// Comptes visibles : ceux des fermes avec accès financier, et les comptes
  /// partagés seulement avec la permission `finance.organization`.
  Future<List<CashAccount>> listCashAccounts(MyOrganization organization, List<MyFarm> farms);
}

/// Les comptes ne sont pas encore exposés par l'API ; en mode local, le filtrage
/// applique les droits du futur moteur financier (étape 2).
class LocalFinanceRepository implements FinanceRepository {
  LocalFinanceRepository(this._source);
  final LocalJsonSource _source;

  @override
  Future<List<CashAccount>> listCashAccounts(MyOrganization organization, List<MyFarm> farms) async {
    final data = await _source.source.read();
    final allowedFarms = {
      for (final f in farms)
        if (f.financeAccess != FinanceAccess.none) f.farm.id,
    };
    final shared = organization.can(OrganizationPermission.financeOrganization);
    return [
      for (final json in data.list('cashAccounts'))
        if (json['organizationId'] == organization.organization.id)
          if (CashAccount.fromJson(json) case final account
              when account.isShared ? shared : allowedFarms.contains(account.farmId))
            account,
    ]..sort((a, b) => a.name.compareTo(b.name));
  }
}

class UnavailableFinanceRepository implements FinanceRepository {
  @override
  Future<List<CashAccount>> listCashAccounts(MyOrganization organization, List<MyFarm> farms) async =>
      throw const NotAvailableFailure('Les comptes de trésorerie ne sont pas encore exposés par l’API (étape 2).');
}

final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  final source = ref.watch(jsonSourceProvider);
  return source is LocalJsonSource ? LocalFinanceRepository(source) : UnavailableFinanceRepository();
});
