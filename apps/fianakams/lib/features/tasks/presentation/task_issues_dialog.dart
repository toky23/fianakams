import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_issue.dart';
import '../domain/task_item.dart';
import 'task_issues_providers.dart';
import 'task_report_drafts_providers.dart';
import 'tasks_providers.dart';

Future<void> showTaskIssuesDialog(
  BuildContext context, {
  required TaskItem task,
  required String currentUserId,
  required bool isFarmManager,
}) => showDialog<void>(
  context: context,
  builder: (context) => _TaskIssuesDialog(task: task, currentUserId: currentUserId, isFarmManager: isFarmManager),
);

class _TaskIssuesDialog extends ConsumerStatefulWidget {
  const _TaskIssuesDialog({required this.task, required this.currentUserId, required this.isFarmManager});

  final TaskItem task;
  final String currentUserId;
  final bool isFarmManager;

  @override
  ConsumerState<_TaskIssuesDialog> createState() => _TaskIssuesDialogState();
}

class _TaskIssuesDialogState extends ConsumerState<_TaskIssuesDialog> {
  static final _random = Random.secure();
  final _descriptionController = TextEditingController();
  final Map<String, TextEditingController> _noteControllers = {};
  TaskIssueSeverity _severity = TaskIssueSeverity.medium;
  bool _isBlocking = false;
  String? _pendingIdempotencyKey;
  bool _submittingCreate = false;
  final Set<String> _updatingIssueIds = {};
  String? _error;
  bool _closingForScopeChange = false;

  TaskIssuesKey get _key => (
    organizationId: widget.task.organizationId,
    farmId: widget.task.farmId,
    taskId: widget.task.id,
    userId: widget.currentUserId,
  );

  bool get _canCreate =>
      widget.currentUserId == widget.task.assigneeUserId &&
      widget.task.status != TaskStatus.done &&
      widget.task.status != TaskStatus.cancelled;

  @override
  void dispose() {
    _descriptionController.dispose();
    for (final c in _noteControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  TextEditingController _noteControllerFor(String issueId) =>
      _noteControllers.putIfAbsent(issueId, TextEditingController.new);

  bool _isScopeStillActive() {
    if (!ref.read(canUseTaskIssuesProvider)) return false;
    if (ref.read(taskCurrentUserIdProvider) != widget.currentUserId) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    if (orgAsync.isLoading || orgAsync.hasError || orgAsync.value?.organization.id != widget.task.organizationId) {
      return false;
    }
    final scopeAsync = ref.read(farmScopeProvider);
    final farms = scopeAsync.value?.farms;
    if (scopeAsync.isLoading || scopeAsync.hasError || farms == null) return false;
    final matchingFarm = farms.where((f) => f.farm.id == widget.task.farmId).firstOrNull;
    if (matchingFarm == null) return false;
    if (widget.isFarmManager) return matchingFarm.isManager;
    final loadedTasks = ref.read(tasksProvider).value;
    if (loadedTasks != null) {
      final currentTask = loadedTasks.where((t) => t.id == widget.task.id).firstOrNull;
      if (currentTask == null || currentTask.assigneeUserId != widget.currentUserId) return false;
    }
    return widget.currentUserId == widget.task.assigneeUserId;
  }

  void _closeIfScopeChanged() {
    if (_closingForScopeChange || !mounted || _isScopeStillActive()) return;
    _closingForScopeChange = true;
    ref.invalidate(taskIssuesProvider(_key));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  String _userDisplayName(String userId) {
    final profile = demoIdentities.where((p) => p.userId == userId).firstOrNull;
    return profile == null ? userId : profile.label;
  }

  Future<void> _submitIssue() async {
    if (_submittingCreate || !_canCreate) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    final validationError = validateTaskIssueDescription(_descriptionController.text);
    if (validationError != null) {
      setState(() => _error = validationError);
      return;
    }
    final repo = ref.read(taskIssuesRepositoryProvider);
    if (repo == null) return;

    // Clé d'idempotence conservée entre les réessais pour éviter tout doublon en cas de panne réseau.
    _pendingIdempotencyKey ??=
        'issue-${DateTime.now().microsecondsSinceEpoch}-${_random.nextInt(1 << 32).toRadixString(16)}';
    setState(() {
      _submittingCreate = true;
      _error = null;
    });

    try {
      await repo.createIssue(
        organizationId: widget.task.organizationId,
        farmId: widget.task.farmId,
        taskId: widget.task.id,
        idempotencyKey: _pendingIdempotencyKey!,
        description: _descriptionController.text,
        severity: _severity,
        isBlocking: _isBlocking,
      );
      if (!mounted) return;
      if (!_isScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      _pendingIdempotencyKey = null;
      _descriptionController.clear();
      setState(() {
        _submittingCreate = false;
        _severity = TaskIssueSeverity.medium;
        _isBlocking = false;
      });
      ref.invalidate(taskIssuesProvider(_key));
      ref.invalidate(tasksProvider);
      ref.invalidate(notificationsProvider);
    } on AppFailure catch (failure) {
      if (!mounted) return;
      if (!_isScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      setState(() {
        _submittingCreate = false;
        _error = failure.message;
      });
    }
  }

  Future<void> _updateStatus(TaskIssue issue, TaskIssueStatus targetStatus) async {
    if (!widget.isFarmManager || _updatingIssueIds.contains(issue.id)) return;
    if (!_isScopeStillActive()) {
      _closeIfScopeChanged();
      return;
    }
    final note = _noteControllerFor(issue.id).text;
    final noteError = validateTaskIssueNote(note);
    if (noteError != null) {
      setState(() => _error = noteError);
      return;
    }
    final repo = ref.read(taskIssuesRepositoryProvider);
    if (repo == null) return;

    setState(() {
      _updatingIssueIds.add(issue.id);
      _error = null;
    });

    try {
      await repo.updateStatus(
        organizationId: widget.task.organizationId,
        farmId: widget.task.farmId,
        taskId: widget.task.id,
        issueId: issue.id,
        status: targetStatus,
        note: note,
      );
      if (!mounted) return;
      if (!_isScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      _noteControllerFor(issue.id).clear();
      setState(() => _updatingIssueIds.remove(issue.id));
      ref.invalidate(taskIssuesProvider(_key));
      ref.invalidate(tasksProvider);
      ref.invalidate(notificationsProvider);
    } on AppFailure catch (failure) {
      if (!mounted) return;
      if (!_isScopeStillActive()) {
        _closeIfScopeChanged();
        return;
      }
      ref.invalidate(taskIssuesProvider(_key));
      setState(() {
        _updatingIssueIds.remove(issue.id);
        _error = failure.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(canUseTaskIssuesProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(taskCurrentUserIdProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(currentOrganizationProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(farmScopeProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(tasksProvider, (_, _) => _closeIfScopeChanged());

    if (_closingForScopeChange || !_isScopeStillActive()) {
      _closeIfScopeChanged();
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final issuesAsync = ref.watch(taskIssuesProvider(_key));

    return AlertDialog(
      key: const Key('task-issues-dialog'),
      title: Text('Signalements — ${widget.task.title}'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 600),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Signaler un souci ne modifie pas automatiquement l’état de la tâche (${widget.task.status.label}).',
                style: theme.textTheme.bodySmall,
              ),
              if (_canCreate) ...[
                const SizedBox(height: FkSpacing.md),
                Text('Signaler un problème', style: theme.textTheme.titleSmall),
                const SizedBox(height: FkSpacing.xs),
                TextField(
                  key: const Key('task-issue-description-field'),
                  controller: _descriptionController,
                  enabled: !_submittingCreate,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: taskIssueDescriptionMaxLength,
                  onChanged: (_) {
                    _pendingIdempotencyKey = null;
                    if (_error != null) setState(() => _error = null);
                  },
                  decoration: const InputDecoration(
                    labelText: 'Description du souci',
                    hintText: 'Décrivez le blocage ou l’anomalie constatée sur la tâche',
                    alignLabelWithHint: true,
                  ),
                ),
                const SizedBox(height: FkSpacing.xs),
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<TaskIssueSeverity>(
                      key: const Key('task-issue-severity-dropdown'),
                      value: _severity,
                      onChanged: _submittingCreate
                          ? null
                          : (value) {
                              if (value != null) {
                                _pendingIdempotencyKey = null;
                                setState(() => _severity = value);
                              }
                            },
                      items: [
                        for (final sev in TaskIssueSeverity.values)
                          DropdownMenuItem(value: sev, child: Text('Gravité : ${sev.label}')),
                      ],
                    ),
                    FilterChip(
                      key: const Key('task-issue-blocking-toggle'),
                      label: const Text('Bloquant'),
                      selected: _isBlocking,
                      onSelected: _submittingCreate
                          ? null
                          : (selected) {
                              _pendingIdempotencyKey = null;
                              setState(() => _isBlocking = selected);
                            },
                    ),
                    FilledButton.icon(
                      key: const Key('task-issue-submit'),
                      onPressed: _submittingCreate ? null : _submitIssue,
                      icon: const Icon(Icons.report_problem_outlined, size: 18),
                      label: const Text('Signaler le souci'),
                    ),
                  ],
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: FkSpacing.sm),
                Text(
                  _error!,
                  key: const Key('task-issue-error'),
                  style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                ),
              ],
              const SizedBox(height: FkSpacing.md),
              Text('Signalements enregistrés', style: theme.textTheme.titleSmall),
              const SizedBox(height: FkSpacing.xs),
              issuesAsync.when(
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(vertical: FkSpacing.md),
                  child: Center(child: CircularProgressIndicator()),
                ),
                error: (error, _) => Text(
                  error is AppFailure ? error.message : 'Impossible de charger les signalements.',
                  key: const Key('task-issues-load-error'),
                  style: theme.textTheme.bodySmall?.copyWith(color: FkColors.danger),
                ),
                data: (issues) {
                  if (issues.isEmpty) {
                    return const Text('Aucun signalement sur cette tâche.', key: Key('task-issues-empty'));
                  }
                  return Column(
                    children: [
                      for (final issue in issues)
                        Container(
                          key: Key('task-issue-card-${issue.id}'),
                          width: double.infinity,
                          margin: const EdgeInsets.only(bottom: FkSpacing.sm),
                          padding: const EdgeInsets.all(FkSpacing.sm),
                          decoration: BoxDecoration(
                            color: FkColors.background,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                              color: issue.isBlocking && issue.isOpen ? FkColors.danger : FkColors.border,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Wrap(
                                spacing: FkSpacing.xs,
                                runSpacing: FkSpacing.xs,
                                children: [
                                  FkStatusBadge(
                                    label: issue.status.label,
                                    tone: switch (issue.status) {
                                      TaskIssueStatus.open => FkTone.warning,
                                      TaskIssueStatus.inProgress => FkTone.info,
                                      TaskIssueStatus.resolved => FkTone.success,
                                    },
                                  ),
                                  FkStatusBadge(
                                    label: 'Gravité : ${issue.severity.label}',
                                    tone: switch (issue.severity) {
                                      TaskIssueSeverity.low => FkTone.neutral,
                                      TaskIssueSeverity.medium => FkTone.warning,
                                      TaskIssueSeverity.high || TaskIssueSeverity.critical => FkTone.danger,
                                    },
                                  ),
                                  if (issue.isBlocking)
                                    const FkStatusBadge(
                                      label: 'Bloquant',
                                      tone: FkTone.danger,
                                      icon: Icons.block_outlined,
                                    ),
                                ],
                              ),
                              const SizedBox(height: FkSpacing.xs),
                              Text(issue.description, style: theme.textTheme.bodyMedium),
                              const SizedBox(height: 4),
                              Text(
                                'Signalé par ${_userDisplayName(issue.authorUserId)} le ${formatTimestampUtc(issue.createdAt)}',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (issue.history.length > 1) ...[
                                const SizedBox(height: FkSpacing.xs),
                                Text(
                                  'Historique :',
                                  style: theme.textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600),
                                ),
                                for (final entry in issue.history)
                                  Text(
                                    '• ${entry.status.label} par ${_userDisplayName(entry.changedByUserId)} '
                                    'le ${formatTimestampUtc(entry.changedAt)}'
                                    '${entry.note == null ? '' : ' — ${entry.note}'}',
                                    style: theme.textTheme.bodySmall,
                                  ),
                              ],
                              if (widget.isFarmManager && issue.isOpen) ...[
                                const SizedBox(height: FkSpacing.sm),
                                TextField(
                                  key: Key('task-issue-note-${issue.id}'),
                                  controller: _noteControllerFor(issue.id),
                                  enabled: !_updatingIssueIds.contains(issue.id),
                                  decoration: const InputDecoration(
                                    labelText: 'Note de suivi (facultative)',
                                    isDense: true,
                                  ),
                                ),
                                const SizedBox(height: FkSpacing.xs),
                                Wrap(
                                  spacing: FkSpacing.xs,
                                  children: [
                                    if (issue.status == TaskIssueStatus.open)
                                      OutlinedButton(
                                        key: Key('task-issue-in-progress-${issue.id}'),
                                        onPressed: _updatingIssueIds.contains(issue.id)
                                            ? null
                                            : () => _updateStatus(issue, TaskIssueStatus.inProgress),
                                        child: const Text('Mettre en traitement'),
                                      ),
                                    FilledButton(
                                      key: Key('task-issue-resolve-${issue.id}'),
                                      onPressed: _updatingIssueIds.contains(issue.id)
                                          ? null
                                          : () => _updateStatus(issue, TaskIssueStatus.resolved),
                                      child: const Text('Résoudre'),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('task-issues-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}
