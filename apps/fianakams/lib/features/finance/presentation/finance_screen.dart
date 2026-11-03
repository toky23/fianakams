import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/domain/farm.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/cash_account.dart';
import 'finance_providers.dart';

class FinanceScreen extends ConsumerWidget {
  const FinanceScreen({super.key});

  IconData _icon(CashAccountType type) => switch (type) {
    CashAccountType.cash => Icons.payments_outlined,
    CashAccountType.bank => Icons.account_balance_outlined,
    CashAccountType.mobileMoney => Icons.phone_android_outlined,
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final scope = ref.watch(farmScopeProvider).value;
    final noFinance = scope != null && scope.farms.every((f) => f.financeAccess == FinanceAccess.none);
    return PageScaffold(
      title: 'Finances',
      subtitle: 'Gestion financière interne par ferme, hors comptabilité légale',
      farmScoped: true,
      body: PageListView(
        children: [
          const ConsolidatedScopeNotice(),
          const PlannedFeatureCard(
            title: 'Opérations financières : étape 2',
            message:
                'Apports, dépenses, ventes, règlements, remboursements, distributions et soldes '
                'ne sont pas encore implémentés. Les comptes ci-dessous sont listés sans solde. '
                'Chaque opération sera rattachée à une ferme ou à l’entreprise, avec des répartitions '
                'explicites ; la vue consolidée additionnera chaque opération une seule fois.',
          ),
          const SizedBox(height: FkSpacing.md),
          if (noFinance) ...[
            const PlannedFeatureCard(
              icon: Icons.lock_outline,
              title: 'Finances non accessibles sur cette ferme',
              message: 'Votre affectation ne comporte pas d’accès financier. Les comptes de la ferme restent masqués.',
            ),
            const SizedBox(height: FkSpacing.md),
          ],
          FkSectionCard(
            title: 'Comptes de trésorerie',
            subtitle: 'Comptes de la ferme et comptes partagés de l’entreprise',
            contentPadding: EdgeInsets.zero,
            child: AsyncValueView(
              value: ref.watch(cashAccountsProvider),
              onRetry: () => retryFromOrganization(ref, cashAccountsProvider),
              isEmpty: (list) => list.isEmpty,
              empty: const EmptyView(title: 'Aucun compte visible'),
              data: (accounts) => Column(
                children: [
                  for (final (index, account) in accounts.indexed) ...[
                    if (index > 0) const Divider(),
                    ListTile(
                      leading: FkIconBadge(
                        icon: _icon(account.type),
                        color: account.isShared ? FkColors.info : FkColors.forest,
                      ),
                      title: Text(account.name),
                      subtitle: Text(
                        account.isShared
                            ? '${account.type.label} · compte partagé de l’entreprise, non réparti entre fermes'
                            : '${account.type.label} · ${scope?.farmName(account.farmId!) ?? 'ferme'}',
                      ),
                      trailing: FkStatusBadge(
                        label: account.isShared ? 'Partagé' : (account.isArchived ? 'Archivé' : 'Ferme'),
                        tone: account.isShared ? FkTone.info : (account.isArchived ? FkTone.neutral : FkTone.success),
                        icon: account.isShared ? Icons.share_outlined : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
