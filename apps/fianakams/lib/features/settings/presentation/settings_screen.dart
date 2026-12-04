import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/auth/auth_session.dart';
import '../../../core/config/app_config.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/local/fixture_data.dart';
import '../../../core/storage/local_database.dart';
import '../../../core/ui/fk_card.dart';
import '../../organization/presentation/organization_providers.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(appConfigProvider);
    final organization = ref.watch(currentOrganizationProvider).value?.organization;
    return PageScaffold(
      title: 'Paramètres',
      subtitle: 'Environnement, entreprise et diagnostics',
      body: PageListView(
        children: [
          _Section(
            title: 'Environnement',
            children: [
              ListTile(
                leading: const FkIconBadge(icon: Icons.dns_outlined, color: FkColors.forest),
                title: const Text('Mode'),
                subtitle: Text(config.mode.label),
              ),
              if (config.apiBaseUrl != null)
                ListTile(
                  leading: const FkIconBadge(icon: Icons.link, color: FkColors.info),
                  title: const Text('API'),
                  subtitle: Text(config.apiBaseUrl.toString()),
                ),
              if (ref.watch(webSignInAvailableProvider))
                ListTile(
                  key: const Key('sign-out'),
                  leading: const FkIconBadge(icon: Icons.logout, color: FkColors.forest),
                  title: const Text('Se déconnecter'),
                  onTap: () => ref.read(authControllerProvider.notifier).signOut(),
                ),
            ],
          ),
          if (organization != null)
            _Section(
              title: 'Entreprise',
              children: [
                ListTile(
                  leading: const FkIconBadge(icon: Icons.business_outlined, color: FkColors.teal),
                  title: Text(organization.name),
                  subtitle: Text(
                    'Devise ${organization.currencyCode} (${organization.currencyDecimals} décimales) · '
                    'fuseau ${organization.timezone}',
                  ),
                ),
              ],
            ),
          if (config.mode.usesFictitiousData)
            _Section(
              title: 'Profil de démonstration',
              children: [
                for (final identity in demoIdentities)
                  ListTile(
                    leading: Icon(
                      identity.userId == ref.watch(demoUserProvider)
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: FkColors.forest,
                    ),
                    title: Text(identity.label),
                    subtitle: Text(identity.description),
                    selected: identity.userId == ref.watch(demoUserProvider),
                    onTap: () => ref.read(demoUserProvider.notifier).select(identity.userId),
                  ),
              ],
            ),
          if (config.mode == AppMode.local)
            _Section(
              title: 'Simulation (mode local)',
              children: [
                SwitchListTile(
                  secondary: const FkIconBadge(icon: Icons.cloud_off_outlined, color: FkColors.warning),
                  title: const Text('Simuler une panne du fournisseur météo'),
                  subtitle: const Text('Le panneau météo affiche alors son état d’erreur.'),
                  value: ref.watch(localSimulationProvider).weatherFailure,
                  onChanged: (value) => ref.read(localSimulationProvider.notifier).setWeatherFailure(value),
                ),
                SwitchListTile(
                  secondary: const FkIconBadge(icon: Icons.wifi_off_outlined, color: FkColors.warning),
                  title: const Text('Simuler une panne réseau'),
                  subtitle: const Text('Les écrans affichent alors leur état d’erreur.'),
                  value: ref.watch(localSimulationProvider).networkFailure,
                  onChanged: (value) => ref.read(localSimulationProvider.notifier).setNetworkFailure(value),
                ),
              ],
            ),
          const _Section(title: 'Stockage local', children: [_StorageProbeTile()]),
          const _Section(
            title: 'À propos',
            children: [
              ListTile(
                leading: FkIconBadge(icon: Icons.info_outline, color: FkColors.neutral),
                title: Text('Fianakams 0.0.1'),
                subtitle: Text(
                  'Étape 0 — socle multi-fermes, météo et suivi foncier de démonstration. Aucune donnée réelle.',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children});
  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: FkSpacing.md),
      child: FkSectionCard(
        title: title,
        contentPadding: const EdgeInsets.only(bottom: FkSpacing.sm),
        child: Column(children: children),
      ),
    );
  }
}

class _StorageProbeResult {
  const _StorageProbeResult(this.rowCount, this.engine);
  final int rowCount;
  final String engine;
}

/// Écrit puis relit une ligne dans la base Drift pour vérifier le stockage sur la plateforme courante.
class _StorageProbeTile extends ConsumerStatefulWidget {
  const _StorageProbeTile();

  @override
  ConsumerState<_StorageProbeTile> createState() => _StorageProbeTileState();
}

class _StorageProbeTileState extends ConsumerState<_StorageProbeTile> {
  Future<_StorageProbeResult>? _probe;

  Future<_StorageProbeResult> _run() async {
    final database = ref.read(localDatabaseProvider);
    await database.writeProbe('diagnostic', DateTime.now().toUtc());
    final count = await database.countProbes();
    final web = webStorageReport.value;
    final engine = kIsWeb
        ? 'Web : ${web?.implementation ?? 'inconnu'}'
              '${web != null && web.missingFeatures.isNotEmpty ? ' (manquant : ${web.missingFeatures.join(', ')})' : ''}'
        : 'SQLite natif (${defaultTargetPlatform.name})';
    return _StorageProbeResult(count, engine);
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<_StorageProbeResult>(
      future: _probe,
      builder: (context, snapshot) {
        final String subtitle;
        if (_probe == null) {
          subtitle = 'Écrit puis relit une ligne de diagnostic dans la base Drift.';
        } else if (snapshot.connectionState != ConnectionState.done) {
          subtitle = 'Test en cours…';
        } else if (snapshot.hasError) {
          subtitle = 'Échec du stockage local : ${snapshot.error.runtimeType}';
        } else {
          final result = snapshot.requireData;
          subtitle = 'Écriture et relecture réussies — ${result.rowCount} ligne(s) · ${result.engine}';
        }
        return ListTile(
          leading: Icon(
            snapshot.hasError ? Icons.error_outline : Icons.storage_outlined,
            color: snapshot.hasError ? Theme.of(context).colorScheme.error : null,
          ),
          title: const Text('Tester le stockage local'),
          subtitle: Text(subtitle, key: const Key('storage-probe-result')),
          trailing: const Icon(Icons.play_arrow),
          onTap: () => setState(() => _probe = _run()),
        );
      },
    );
  }
}
