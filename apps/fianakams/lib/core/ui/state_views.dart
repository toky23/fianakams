import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../errors/app_failure.dart';

class LoadingView extends StatelessWidget {
  const LoadingView({super.key, this.label = 'Chargement…'});
  final String label;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Semantics(
        label: label,
        child: const Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()),
      ),
    );
  }
}

class EmptyView extends StatelessWidget {
  const EmptyView({super.key, required this.title, this.message, this.icon = Icons.inbox_outlined});
  final String title;
  final String? message;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 48, color: theme.colorScheme.outline),
            const SizedBox(height: 12),
            Text(title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
            if (message != null) ...[
              const SizedBox(height: 4),
              Text(message!, style: theme.textTheme.bodyMedium, textAlign: TextAlign.center),
            ],
          ],
        ),
      ),
    );
  }
}

class FailureView extends StatelessWidget {
  const FailureView({super.key, required this.failure, this.onRetry});
  final AppFailure failure;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final requestId = failure.requestId;
    final icon = failure is NotAvailableFailure ? Icons.construction_outlined : Icons.error_outline;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 48, color: theme.colorScheme.error),
              const SizedBox(height: 12),
              Text(failure.title, style: theme.textTheme.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 4),
              Text(failure.message, textAlign: TextAlign.center),
              if (requestId != null) ...[
                const SizedBox(height: 8),
                TextButton.icon(
                  icon: const Icon(Icons.copy, size: 16),
                  label: Text('Référence : $requestId'),
                  onPressed: () => Clipboard.setData(ClipboardData(text: requestId)),
                ),
              ],
              if (onRetry != null && failure.retryable) ...[
                const SizedBox(height: 12),
                FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('Réessayer')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Affiche les trois états d'une valeur asynchrone : chargement, erreur, données (ou vide).
class AsyncValueView<T> extends StatelessWidget {
  const AsyncValueView({super.key, required this.value, required this.data, this.onRetry, this.isEmpty, this.empty});

  final AsyncValue<T> value;
  final Widget Function(T data) data;
  final VoidCallback? onRetry;
  final bool Function(T data)? isEmpty;
  final Widget? empty;

  @override
  Widget build(BuildContext context) {
    final current = value;
    if (current.isLoading && !current.hasValue) return const LoadingView();
    if (current.hasError) {
      return FailureView(failure: asAppFailure(current.error!), onRetry: onRetry);
    }
    final result = current.requireValue;
    if (isEmpty?.call(result) ?? false) {
      return empty ?? const EmptyView(title: 'Aucun élément');
    }
    return data(result);
  }
}
