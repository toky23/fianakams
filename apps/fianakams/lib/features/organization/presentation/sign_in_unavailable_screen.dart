import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/auth/auth_session.dart';

/// Connexion du mode connecté. Sans Cognito configuré, ou hors navigateur, le build reste fermé.
class SignInUnavailableScreen extends ConsumerWidget {
  const SignInUnavailableScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(webSignInAvailableProvider)) return const _InvitationSignIn();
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

/// Aucune inscription libre : seuls les comptes invités peuvent se connecter.
class _InvitationSignIn extends ConsumerWidget {
  const _InvitationSignIn();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final error = ref.watch(authControllerProvider).error;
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
                Icon(Icons.lock_outline, size: 48, color: theme.colorScheme.primary),
                const SizedBox(height: 12),
                Text('Connexion sur invitation', style: theme.textTheme.titleLarge),
                const SizedBox(height: 8),
                const Text(
                  'Il n’y a pas d’inscription libre. Utilisez le courriel d’invitation, '
                  'puis le mot de passe temporaire qu’il contient. Choisissez ensuite votre mot de passe.',
                  textAlign: TextAlign.center,
                ),
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    error,
                    key: const Key('sign-in-error'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('sign-in'),
                  onPressed: () => ref.read(authControllerProvider.notifier).startSignIn(),
                  child: const Text('Se connecter'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
