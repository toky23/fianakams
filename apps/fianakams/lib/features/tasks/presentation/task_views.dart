import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/status_badge.dart';
import '../domain/task_item.dart';
import '../domain/task_report_draft.dart';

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

/// Repère de brouillon local / état d'envoi d'un compte rendu de tâche.
class TaskReportDraftBadge extends StatelessWidget {
  const TaskReportDraftBadge({super.key, required this.draft});
  final TaskReportDraft draft;

  @override
  Widget build(BuildContext context) {
    final photoCount = draft.photos.length;
    final confirmedCount = draft.photos.where((p) => p.status == PendingPhotoStatus.confirmed).length;
    final (label, tone, icon) = switch (draft.status) {
      TaskReportLocalStatus.localDraft => (
        photoCount == 0
            ? draft.status.shortLabel
            : '${draft.status.shortLabel} · $photoCount photo${photoCount > 1 ? 's' : ''} '
                  'fictive${photoCount > 1 ? 's' : ''} (sur appareil, non envoyée${photoCount > 1 ? 's' : ''})',
        FkTone.warning,
        Icons.cloud_off_outlined,
      ),
      TaskReportLocalStatus.queued => (
        photoCount == 0
            ? draft.status.shortLabel
            : '${draft.status.shortLabel} · $confirmedCount/$photoCount photo${photoCount > 1 ? 's' : ''}',
        FkTone.warning,
        Icons.schedule_send_outlined,
      ),
      TaskReportLocalStatus.syncing => (
        photoCount == 0
            ? draft.status.shortLabel
            : '${draft.status.shortLabel} · $confirmedCount/$photoCount photo${photoCount > 1 ? 's' : ''}',
        FkTone.info,
        Icons.sync,
      ),
      TaskReportLocalStatus.synced => (
        photoCount == 0
            ? draft.status.shortLabel
            : '${draft.status.shortLabel} · $photoCount photo${photoCount > 1 ? 's' : ''} confirmée${photoCount > 1 ? 's' : ''}',
        FkTone.success,
        Icons.cloud_done_outlined,
      ),
      TaskReportLocalStatus.syncFailed => (draft.status.shortLabel, FkTone.danger, Icons.error_outline),
    };
    return FkStatusBadge(label: label, tone: tone, icon: icon);
  }
}

/// Tableau des tâches pour les écrans larges.
class TaskTable extends StatelessWidget {
  const TaskTable({
    super.key,
    required this.tasks,
    this.farmLabel,
    this.overdueTaskIds = const {},
    this.onOpenInstructions,
    this.reportDrafts = const {},
    this.canEditReportDraft,
    this.onOpenReportDraft,
    this.canReviewReport,
    this.onOpenReportReview,
    this.canOpenIssues,
    this.onOpenIssues,
  });
  final List<TaskItem> tasks;

  /// Ouvre le détail en lecture des consignes de la tâche choisie ; `null` par défaut (aucune ouverture).
  /// Seules les tâches qui ont des consignes ou des consignes complémentaires sont cliquables.
  final void Function(TaskItem task)? onOpenInstructions;

  /// Tâches à repérer « En retard » ; vide par défaut (aucun repère).
  final Set<String> overdueTaskIds;

  /// Nom de la ferme de chaque tâche, affiché en vue consolidée.
  final String Function(String farmId)? farmLabel;

  /// Brouillons locaux du compte actif, indexés par identifiant de tâche.
  final Map<String, TaskReportDraft> reportDrafts;

  /// Indique si le compte actif peut créer ou modifier un brouillon local sur cette tâche.
  final bool Function(TaskItem task)? canEditReportDraft;

  /// Ouvre la saisie locale du brouillon de compte rendu pour une tâche éligible.
  final void Function(TaskItem task)? onOpenReportDraft;

  /// Indique si le responsable courant peut examiner/valider le compte rendu serveur de cette tâche.
  final bool Function(TaskItem task)? canReviewReport;

  /// Ouvre l'examen responsable du compte rendu serveur d'une tâche éligible.
  final void Function(TaskItem task)? onOpenReportReview;

  /// Indique si le dialogue de signalements de souci est accessible sur la tâche.
  final bool Function(TaskItem task)? canOpenIssues;

  /// Ouvre le dialogue de signalements de souci sur la tâche.
  final void Function(TaskItem task)? onOpenIssues;

  TaskReportDraft? _draftFor(TaskItem task) {
    final draft = reportDrafts[task.id];
    if (draft == null) return null;
    return draft.organizationId == task.organizationId &&
            draft.farmId == task.farmId &&
            draft.taskId == task.id &&
            draft.userId == task.assigneeUserId
        ? draft
        : null;
  }

  bool _canEdit(TaskItem task) => onOpenReportDraft != null && (canEditReportDraft?.call(task) ?? false);

  bool _canReview(TaskItem task) => onOpenReportReview != null && (canReviewReport?.call(task) ?? false);

  bool _canIssues(TaskItem task) => onOpenIssues != null && (canOpenIssues?.call(task) ?? false);

  bool get _showReportColumn => tasks.any((t) => _canEdit(t) || _canReview(t) || _draftFor(t) != null);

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

  ValueChanged<bool?>? _opener(TaskItem task) {
    final open = onOpenInstructions;
    return open == null || !task.hasInstructionDetails ? null : (_) => open(task);
  }

  Widget _table() {
    final showReportColumn = _showReportColumn;
    return DataTable(
      showCheckboxColumn: false,
      columnSpacing: showReportColumn ? 20 : null,
      horizontalMargin: showReportColumn ? 16 : null,
      columns: [
        const DataColumn(label: Text('Tâche')),
        if (farmLabel != null) const DataColumn(label: Text('Ferme')),
        const DataColumn(label: Text('Prévue le')),
        const DataColumn(label: Text('Heure')),
        const DataColumn(label: Text('Durée estimée')),
        const DataColumn(label: Text('Priorité')),
        const DataColumn(label: Text('État')),
        if (showReportColumn) const DataColumn(label: Text('Compte rendu')),
      ],
      rows: [
        for (final task in tasks)
          DataRow(
            onSelectChanged: _opener(task),
            cells: [
              DataCell(
                !task.hasInstructionDetails || onOpenInstructions == null
                    ? Text(task.title, overflow: TextOverflow.ellipsis)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Flexible(child: Text(task.title, overflow: TextOverflow.ellipsis)),
                          const SizedBox(width: FkSpacing.sm),
                          Icon(
                            Icons.notes,
                            key: Key('task-instructions-hint-${task.id}'),
                            size: 18,
                            color: FkColors.textMuted,
                            semanticLabel: 'Consignes disponibles',
                          ),
                        ],
                      ),
              ),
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
              if (showReportColumn) DataCell(_reportCell(task)),
            ],
          ),
      ],
    );
  }

  Widget _reportCell(TaskItem task) {
    final draft = _draftFor(task);
    final editable = _canEdit(task);
    final reviewable = _canReview(task);
    final issuable = _canIssues(task);
    if (!editable && !reviewable && !issuable && draft == null && !task.hasBlockingIssue) return const Text('—');
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (task.hasBlockingIssue) ...[
          FkStatusBadge(
            key: Key('task-blocking-issue-badge-${task.id}'),
            label: 'Souci bloquant',
            tone: FkTone.danger,
            icon: Icons.block_outlined,
          ),
          const SizedBox(width: FkSpacing.xs),
        ],
        if (draft != null) ...[
          TaskReportDraftBadge(key: Key('task-report-badge-${task.id}'), draft: draft),
          if (editable || reviewable || issuable) const SizedBox(width: FkSpacing.sm),
        ],
        if (editable) ...[
          TextButton.icon(
            key: Key('task-report-open-${task.id}'),
            onPressed: () => onOpenReportDraft!(task),
            icon: const Icon(Icons.edit_note_outlined, size: 18),
            label: Text(draft == null ? 'Brouillon local' : 'Modifier'),
          ),
          if (reviewable || issuable) const SizedBox(width: FkSpacing.xs),
        ],
        if (reviewable) ...[
          TextButton.icon(
            key: Key('task-report-review-open-${task.id}'),
            onPressed: () => onOpenReportReview!(task),
            icon: Icon(
              task.status == TaskStatus.submitted ? Icons.fact_check_outlined : Icons.visibility_outlined,
              size: 18,
            ),
            label: Text(task.status == TaskStatus.submitted ? 'Examiner' : 'Voir le compte rendu'),
          ),
          if (issuable) const SizedBox(width: FkSpacing.xs),
        ],
        if (issuable)
          TextButton.icon(
            key: Key('task-issues-open-${task.id}'),
            onPressed: () => onOpenIssues!(task),
            icon: const Icon(Icons.report_problem_outlined, size: 18),
            label: const Text('Soucis'),
          ),
      ],
    );
  }
}

/// Liste de cartes tactiles pour téléphone : pas de tableau réduit.
class TaskCardList extends StatelessWidget {
  const TaskCardList({
    super.key,
    required this.tasks,
    this.farmLabel,
    this.overdueTaskIds = const {},
    this.onOpenInstructions,
    this.reportDrafts = const {},
    this.canEditReportDraft,
    this.onOpenReportDraft,
    this.canReviewReport,
    this.onOpenReportReview,
    this.canOpenIssues,
    this.onOpenIssues,
  });
  final List<TaskItem> tasks;
  final String Function(String farmId)? farmLabel;

  /// Tâches à repérer « En retard » ; vide par défaut (aucun repère).
  final Set<String> overdueTaskIds;

  /// Ouvre le détail en lecture des consignes de la tâche choisie ; `null` par défaut (aucune ouverture).
  /// Seules les tâches qui ont des consignes ou des consignes complémentaires proposent le bouton.
  final void Function(TaskItem task)? onOpenInstructions;

  /// Brouillons locaux du compte actif, indexés par identifiant de tâche.
  final Map<String, TaskReportDraft> reportDrafts;

  /// Indique si le compte actif peut créer ou modifier un brouillon local sur cette tâche.
  final bool Function(TaskItem task)? canEditReportDraft;

  /// Ouvre la saisie locale du brouillon de compte rendu pour une tâche éligible.
  final void Function(TaskItem task)? onOpenReportDraft;

  /// Indique si le responsable courant peut examiner/valider le compte rendu serveur de cette tâche.
  final bool Function(TaskItem task)? canReviewReport;

  /// Ouvre l'examen responsable du compte rendu serveur d'une tâche éligible.
  final void Function(TaskItem task)? onOpenReportReview;

  /// Indique si le dialogue de signalements de souci est accessible sur la tâche.
  final bool Function(TaskItem task)? canOpenIssues;

  /// Ouvre le dialogue de signalements de souci sur la tâche.
  final void Function(TaskItem task)? onOpenIssues;

  TaskReportDraft? _draftFor(TaskItem task) {
    final draft = reportDrafts[task.id];
    if (draft == null) return null;
    return draft.organizationId == task.organizationId &&
            draft.farmId == task.farmId &&
            draft.taskId == task.id &&
            draft.userId == task.assigneeUserId
        ? draft
        : null;
  }

  bool _canEdit(TaskItem task) => onOpenReportDraft != null && (canEditReportDraft?.call(task) ?? false);

  bool _canReview(TaskItem task) => onOpenReportReview != null && (canReviewReport?.call(task) ?? false);

  bool _canIssues(TaskItem task) => onOpenIssues != null && (canOpenIssues?.call(task) ?? false);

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
                            if (_draftFor(task) case final draft?)
                              TaskReportDraftBadge(key: Key('task-report-badge-${task.id}'), draft: draft),
                          ],
                        ),
                        if ((task.hasInstructionDetails && onOpenInstructions != null) ||
                            _canEdit(task) ||
                            _canReview(task))
                          Padding(
                            padding: const EdgeInsets.only(top: FkSpacing.xs),
                            child: Wrap(
                              spacing: FkSpacing.xs,
                              runSpacing: FkSpacing.xs,
                              children: [
                                if (task.hasInstructionDetails && onOpenInstructions != null)
                                  TextButton.icon(
                                    key: Key('task-instructions-open-${task.id}'),
                                    onPressed: () => onOpenInstructions!(task),
                                    icon: const Icon(Icons.notes, size: 18),
                                    label: const Text('Voir les consignes'),
                                  ),
                                if (_canEdit(task))
                                  TextButton.icon(
                                    key: Key('task-report-open-${task.id}'),
                                    onPressed: () => onOpenReportDraft!(task),
                                    icon: const Icon(Icons.edit_note_outlined, size: 18),
                                    label: Text(
                                      _draftFor(task) != null ? 'Modifier le brouillon' : 'Compte rendu hors connexion',
                                    ),
                                  ),
                                if (_canReview(task))
                                  TextButton.icon(
                                    key: Key('task-report-review-open-${task.id}'),
                                    onPressed: () => onOpenReportReview!(task),
                                    icon: Icon(
                                      task.status == TaskStatus.submitted
                                          ? Icons.fact_check_outlined
                                          : Icons.visibility_outlined,
                                      size: 18,
                                    ),
                                    label: Text(
                                      task.status == TaskStatus.submitted
                                          ? 'Examiner le compte rendu'
                                          : 'Voir le compte rendu',
                                    ),
                                  ),
                                if (task.hasBlockingIssue)
                                  FkStatusBadge(
                                    key: Key('task-blocking-issue-badge-${task.id}'),
                                    label: 'Souci bloquant',
                                    tone: FkTone.danger,
                                    icon: Icons.block_outlined,
                                  ),
                                if (_canIssues(task))
                                  TextButton.icon(
                                    key: Key('task-issues-open-${task.id}'),
                                    onPressed: () => onOpenIssues!(task),
                                    icon: const Icon(Icons.report_problem_outlined, size: 18),
                                    label: const Text('Soucis'),
                                  ),
                              ],
                            ),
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
