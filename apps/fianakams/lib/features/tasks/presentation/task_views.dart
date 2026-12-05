import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/status_badge.dart';
import '../domain/task_item.dart';

FkTone taskStatusTone(TaskStatus status) => switch (status) {
  TaskStatus.todo => FkTone.neutral,
  TaskStatus.inProgress => FkTone.info,
  TaskStatus.submitted => FkTone.warning,
  TaskStatus.done => FkTone.success,
  TaskStatus.cancelled => FkTone.neutral,
};

Color taskStatusColor(TaskStatus status) => switch (status) {
  TaskStatus.todo => FkColors.neutral,
  TaskStatus.inProgress => FkColors.info,
  TaskStatus.submitted => FkColors.warning,
  TaskStatus.done => FkColors.success,
  TaskStatus.cancelled => FkColors.border,
};

class TaskStatusBadge extends StatelessWidget {
  const TaskStatusBadge({super.key, required this.status});
  final TaskStatus status;

  @override
  Widget build(BuildContext context) => FkStatusBadge(
    label: status.label,
    tone: taskStatusTone(status),
    icon: status == TaskStatus.cancelled ? Icons.cancel_outlined : null,
  );
}

class TaskPriorityLabel extends StatelessWidget {
  const TaskPriorityLabel({super.key, required this.priority});
  final TaskPriority priority;

  @override
  Widget build(BuildContext context) {
    final high = priority == TaskPriority.high;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          high ? Icons.keyboard_double_arrow_up : Icons.drag_handle,
          size: 16,
          color: high ? FkColors.danger : FkColors.textMuted,
        ),
        const SizedBox(width: 4),
        Text(priority.label),
      ],
    );
  }
}

/// Repère « En retard » : libellé et icône accompagnent la teinte, lisible sans la couleur.
class TaskOverdueBadge extends StatelessWidget {
  const TaskOverdueBadge({super.key});

  @override
  Widget build(BuildContext context) => const FkStatusBadge(label: 'En retard', tone: FkTone.danger, icon: Icons.alarm);
}

/// Tableau des tâches pour les écrans larges.
class TaskTable extends StatelessWidget {
  const TaskTable({super.key, required this.tasks, this.farmLabel, this.overdueTaskIds = const {}});
  final List<TaskItem> tasks;

  /// Tâches à repérer « En retard » ; vide par défaut (aucun repère).
  final Set<String> overdueTaskIds;

  /// Nom de la ferme de chaque tâche, affiché en vue consolidée.
  final String Function(String farmId)? farmLabel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: _table(),
        ),
      ),
    );
  }

  Widget _table() {
    return DataTable(
      columns: [
        const DataColumn(label: Text('Tâche')),
        if (farmLabel != null) const DataColumn(label: Text('Ferme')),
        const DataColumn(label: Text('Prévue le')),
        const DataColumn(label: Text('Heure')),
        const DataColumn(label: Text('Durée estimée')),
        const DataColumn(label: Text('Priorité')),
        const DataColumn(label: Text('État')),
      ],
      rows: [
        for (final task in tasks)
          DataRow(
            cells: [
              DataCell(Text(task.title, overflow: TextOverflow.ellipsis)),
              if (farmLabel case final label?) DataCell(Text(label(task.farmId))),
              DataCell(Text(formatLocalDate(task.localDate))),
              DataCell(Text(task.scheduledTime ?? '—')),
              DataCell(Text(task.estimatedMinutes == null ? '—' : '${task.estimatedMinutes} min')),
              DataCell(TaskPriorityLabel(priority: task.priority)),
              DataCell(
                overdueTaskIds.contains(task.id)
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TaskStatusBadge(status: task.status),
                          const SizedBox(width: FkSpacing.sm),
                          TaskOverdueBadge(key: Key('task-overdue-${task.id}')),
                        ],
                      )
                    : TaskStatusBadge(status: task.status),
              ),
            ],
          ),
      ],
    );
  }
}

/// Liste de cartes tactiles pour téléphone : pas de tableau réduit.
class TaskCardList extends StatelessWidget {
  const TaskCardList({super.key, required this.tasks, this.farmLabel, this.overdueTaskIds = const {}});
  final List<TaskItem> tasks;
  final String Function(String farmId)? farmLabel;

  /// Tâches à repérer « En retard » ; vide par défaut (aucun repère).
  final Set<String> overdueTaskIds;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        for (final task in tasks)
          Padding(
            padding: const EdgeInsets.only(bottom: FkSpacing.sm + 4),
            child: FkCard(
              child: Row(
                children: [
                  FkIconBadge(icon: Icons.task_alt, color: taskStatusColor(task.status)),
                  const SizedBox(width: FkSpacing.sm + 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(task.title, style: theme.textTheme.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          '${farmLabel != null ? '${farmLabel!(task.farmId)} · ' : ''}'
                          'Prévue le ${formatLocalDate(task.localDate)}'
                          '${task.scheduledTime == null ? '' : ' à ${task.scheduledTime}'}'
                          '${task.estimatedMinutes == null ? '' : ' · durée estimée ${task.estimatedMinutes} min'}'
                          ' · priorité ${task.priority.label.toLowerCase()}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: FkSpacing.sm),
                        Wrap(
                          spacing: FkSpacing.sm,
                          runSpacing: FkSpacing.xs,
                          children: [
                            TaskStatusBadge(status: task.status),
                            if (overdueTaskIds.contains(task.id)) TaskOverdueBadge(key: Key('task-overdue-${task.id}')),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
