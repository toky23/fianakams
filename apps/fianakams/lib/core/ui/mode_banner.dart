import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme.dart';
import '../config/app_config.dart';
import '../local/demo_identity.dart';
import '../local/fixture_data.dart';

/// Bandeau permanent indiquant que les données affichées sont fictives.
class ModeBannerFrame extends ConsumerWidget {
  const ModeBannerFrame({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mode = ref.watch(appConfigProvider).mode;
    if (!mode.usesFictitiousData) return child;
    final simulation = ref.watch(localSimulationProvider);
    final scheme = Theme.of(context).colorScheme;
    final userId = ref.watch(demoUserProvider);
    final profile = demoIdentities.where((i) => i.userId == userId).firstOrNull?.label;
    final text = [
      mode.label,
      if (profile != null) 'profil $profile',
      if (simulation.networkFailure && mode == AppMode.local) 'panne réseau simulée',
    ].join(' · ');
    return Column(
      children: [
        Material(
          color: scheme.fictitiousBackground,
          child: SafeArea(
            bottom: false,
            child: Semantics(
              container: true,
              liveRegion: true,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.science_outlined, size: 18, color: scheme.fictitiousForeground),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        text,
                        key: const Key('mode-banner'),
                        style: TextStyle(color: scheme.fictitiousForeground, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        Expanded(
          child: MediaQuery.removePadding(context: context, removeTop: true, child: child),
        ),
      ],
    );
  }
}
