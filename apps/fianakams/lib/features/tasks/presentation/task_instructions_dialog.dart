import 'package:flutter/material.dart';

import '../domain/task_item.dart';

/// Détail en lecture seule des consignes et des consignes complémentaires d'une tâche déjà chargée : aucune
/// lecture de fournisseur, aucun appel réseau, aucune action autre que la fermeture. Chaque texte a sa propre
/// section, présente seulement s'il existe. Sans aucun des deux, rien n'est ouvert.
Future<void> showTaskInstructions(BuildContext context, TaskItem task) {
  final instructions = task.instructions;
  final notes = task.notes;
  if (instructions == null && notes == null) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (context) {
      final headingStyle = Theme.of(context).textTheme.titleSmall;
      return AlertDialog(
        key: const Key('task-instructions-dialog'),
        title: Text(task.title),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (instructions != null) ...[
                  Text('Consignes', key: const Key('task-instructions-heading'), style: headingStyle),
                  const SizedBox(height: 8),
                  SelectableText(instructions, key: const Key('task-instructions-text')),
                ],
                if (instructions != null && notes != null) const SizedBox(height: 16),
                if (notes != null) ...[
                  Text('Consignes complémentaires', key: const Key('task-notes-heading'), style: headingStyle),
                  const SizedBox(height: 8),
                  SelectableText(notes, key: const Key('task-notes-text')),
                ],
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
      );
    },
  );
}
