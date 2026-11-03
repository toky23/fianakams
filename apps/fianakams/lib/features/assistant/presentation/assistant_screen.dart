import 'package:flutter/material.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';

/// Écran réservé : aucun appel IA n'est effectué avant l'étape 5.
class AssistantScreen extends StatelessWidget {
  const AssistantScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return const PageScaffold(
      title: 'Assistant IA',
      subtitle: 'Questions sur les données que vous êtes autorisé à consulter',
      body: PageListView(
        children: [
          PlannedFeatureCard(
            title: 'Assistant non activé',
            message:
                'Aucun appel à un modèle d’IA n’est effectué à cette étape. L’assistant répondra '
                'plus tard uniquement à partir des données que vous êtes autorisé à consulter, '
                'en précisant période, filtres, fraîcheur et références. Il ne pourra ni valider, '
                'ni distribuer, ni modifier des droits, ni prescrire de soins.',
          ),
          SizedBox(height: FkSpacing.md),
          TextField(
            enabled: false,
            decoration: InputDecoration(
              labelText: 'Votre question',
              hintText: 'Indisponible pour le moment',
              prefixIcon: Icon(Icons.auto_awesome_outlined),
            ),
          ),
        ],
      ),
    );
  }
}
