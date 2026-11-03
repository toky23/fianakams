import 'package:flutter/material.dart';

/// Mode connecté : l'intégration Cognito n'est pas encore réalisée.
class SignInUnavailableScreen extends StatelessWidget {
  const SignInUnavailableScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Connexion')),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.lock_clock_outlined, size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Connexion pas encore disponible', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Le mode connecté nécessite l’intégration d’Amazon Cognito '
                  '(Authorization Code avec PKCE), qui reste à valider sur Android, iOS et le web. '
                  'Utilisez le mode local (FIANAKAMS_MODE=local) pour explorer l’application '
                  'avec des données fictives.',
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
