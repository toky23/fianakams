import 'package:flutter/material.dart';

import '../domain/task_item.dart';

/// Détail en lecture seule des consignes d'une tâche déjà chargée : aucune lecture de fournisseur, aucun
/// appel réseau, aucune action autre que la fermeture. Sans consignes, rien n'est ouvert.
Future<void> showTaskInstructions(BuildContext context, TaskItem task) {
  final instructions = task.instructions;
  if (instructions == null) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      key: const Key('task-instructions-dialog'),
      title: Text(task.title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Consignes', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 8),
              SelectableText(instructions, key: const Key('task-instructions-text')),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('task-instructions-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    ),
  );
}
