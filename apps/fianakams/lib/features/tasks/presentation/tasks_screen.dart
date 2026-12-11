import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../notifications/presentation/notifications_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_item.dart';
import '../domain/task_overdue.dart';
import '../domain/task_report_draft.dart';
import 'task_instructions_dialog.dart';
import 'task_issues_dialog.dart';
import 'task_issues_providers.dart';
import 'task_recurrence_preview_dialog.dart';
import 'task_report_draft_dialog.dart';
import 'task_report_drafts_providers.dart';
import 'task_report_review_dialog.dart';
import 'task_report_review_providers.dart';
import 'task_views.dart';
import 'tasks_providers.dart';

class TasksScreen extends ConsumerStatefulWidget {
  const TasksScreen({super.key});

  @override
  ConsumerState<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends ConsumerState<TasksScreen> {
  final _search = TextEditingController();
  Set<TaskStatus> _statuses = {TaskStatus.todo, TaskStatus.inProgress, TaskStatus.submitted};
  bool _overdueOnly = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<TaskItem> _filter(List<TaskItem> tasks, Set<String> overdueIds) {
    final query = _search.text.trim().toLowerCase();
    return tasks
        .where((t) => _statuses.contains(t.status))
        .where((t) => !_overdueOnly || overdueIds.contains(t.id))
        .where((t) => query.isEmpty || t.title.toLowerCase().contains(query))
        .toList();
  }

  void _toggle(TaskStatus status, bool selected) {
    setState(() {
      _statuses = {..._statuses};
      selected ? _statuses.add(status) : _statuses.remove(status);
    });
  }

  @override
  Widget build(BuildContext context) {
    final orgAsync = ref.watch(currentOrganizationProvider);
    final scopeAsync = ref.watch(farmScopeProvider);
    final scope = scopeAsync.isLoading || scopeAsync.hasError ? null : scopeAsync.value;
    final organizationId = orgAsync.isLoading || orgAsync.hasError ? null : orgAsync.value?.organization.id;
    final scopeFarmIds = scope == null ? const <String>{} : scope.farms.map((f) => f.farm.id).toSet();
    final farmLabel = scope != null && scope.isAll ? scope.farmName : null;
    final tasksValue = ref.watch(tasksProvider);
    final allTasks = tasksValue.value;
    final currentUserId = ref.watch(taskCurrentUserIdProvider);
    final draftsAsync = ref.watch(taskReportDraftsProvider);
    // Ne jamais réutiliser la valeur précédente d'AsyncValue pendant un rechargement
    // ou un changement de profil / entreprise / ferme.
    final scopeReady =
        currentUserId != null &&
        organizationId != null &&
        scope != null &&
        !draftsAsync.isLoading &&
        !draftsAsync.hasError;
    final reportDrafts = scopeReady
        ? filterDraftsForScope(
            draftsAsync.value ?? const <String, TaskReportDraft>{},
            organizationId: organizationId,
            userId: currentUserId,
            farmIds: scopeFarmIds,
          )
        : const <String, TaskReportDraft>{};
    // Sans périmètre ou sans liste chargée, rien n'est classé en retard.
    final overdueIds = scope == null || allTasks == null
        ? const <String>{}
        : overdueTaskIds(tasks: allTasks, farms: scope.farms.map((f) => f.farm), now: ref.watch(clockProvider)());
    bool canEditTask(TaskItem task) =>
        scopeReady &&
        task.organizationId == organizationId &&
        scopeFarmIds.contains(task.farmId) &&
        canEditTaskReportDraft(task: task, currentUserId: currentUserId);
    void openDraft(TaskItem task) {
      final userId = currentUserId;
      if (userId == null || !canEditTask(task)) return;
      final draft = reportDrafts[task.id];
      final scopedDraft = draft != null && draft.matchesScope(task: task, userId: userId) ? draft : null;
      showTaskReportDraftDialog(context, task: task, userId: userId, initialDraft: scopedDraft);
    }

    final canSyncReports = ref.watch(canSyncTaskReportsProvider);
    final canReviewReports = ref.watch(canReviewTaskReportsProvider);
    final canUseIssues = ref.watch(canUseTaskIssuesProvider);
    final managedFarmIds = scope == null
        ? const <String>{}
        : scope.farms.where((f) => f.isManager).map((f) => f.farm.id).toSet();
    bool canReviewTask(TaskItem task) =>
        canReviewReports &&
        scopeReady &&
        task.organizationId == organizationId &&
        managedFarmIds.contains(task.farmId) &&
        (task.status == TaskStatus.submitted || task.status == TaskStatus.done || task.status == TaskStatus.inProgress);
    bool canOpenTaskIssues(TaskItem task) =>
        canUseIssues &&
        scopeReady &&
        task.organizationId == organizationId &&
        (managedFarmIds.contains(task.farmId) || task.assigneeUserId == currentUserId);
    void openIssues(TaskItem task) {
      final userId = currentUserId;
      if (userId == null || !canOpenTaskIssues(task)) return;
      showTaskIssuesDialog(
        context,
        task: task,
        currentUserId: userId,
        isFarmManager: managedFarmIds.contains(task.farmId),
      );
    }

    final pendingIssueNav = ref.watch(pendingTaskIssueNavigationProvider);
    if (pendingIssueNav != null && scopeReady && allTasks != null) {
      final expectedNav = pendingIssueNav;
      final expectedUserId = currentUserId;
      final expectedOrgId = organizationId;
      final targetTask = allTasks
          .where(
            (t) =>
                t.id == expectedNav.taskId &&
                t.farmId == expectedNav.farmId &&
                t.organizationId == expectedNav.organizationId,
          )
          .firstOrNull;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        // Ne jamais effacer une nouvelle cible arrivée entre-temps.
        if (ref.read(pendingTaskIssueNavigationProvider) != expectedNav) return;
        ref.read(pendingTaskIssueNavigationProvider.notifier).clear();

        final latestUserId = ref.read(taskCurrentUserIdProvider);
        final latestOrgAsync = ref.read(currentOrganizationProvider);
        final latestOrgId = latestOrgAsync.isLoading || latestOrgAsync.hasError
            ? null
            : latestOrgAsync.value?.organization.id;
        final latestScopeAsync = ref.read(farmScopeProvider);
        final latestScope = latestScopeAsync.isLoading || latestScopeAsync.hasError ? null : latestScopeAsync.value;
        final latestManagedFarmIds = latestScope == null
            ? const <String>{}
            : latestScope.farms.where((f) => f.isManager).map((f) => f.farm.id).toSet();

        if (latestUserId == null ||
            latestUserId != expectedUserId ||
            latestOrgId != expectedOrgId ||
            targetTask == null ||
            targetTask.organizationId != latestOrgId ||
            !ref.read(canUseTaskIssuesProvider) ||
            !latestManagedFarmIds.contains(targetTask.farmId)) {
          return;
        }
        showTaskIssuesDialog(context, task: targetTask, currentUserId: latestUserId, isFarmManager: true);
      });
    }

    void openReview(TaskItem task) {
      final userId = currentUserId;
      if (userId == null || !canReviewTask(task)) return;
      showTaskReportReviewDialog(context, task: task, reviewerUserId: userId);
    }

    final syncUiState = ref.watch(taskReportSyncControllerProvider);
    final pendingSyncCount = canSyncReports
        ? reportDrafts.values.where((d) => d.needsSync || d.status == TaskReportLocalStatus.syncFailed).length
        : 0;

    final singleFarm = scope?.single;
    final canPreviewRecurrence =
        ref.watch(canUseLocalRecurrencePreviewProvider) &&
        currentUserId != null &&
        organizationId != null &&
        singleFarm != null &&
        singleFarm.isManager;

    return PageScaffold(
      title: 'Tâches',
      subtitle: 'Travail quotidien de la ferme choisie',
      farmScoped: true,
      body: PageListView(
        children: [
          const ConsolidatedScopeNotice(),
          FkCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _search,
                  onChanged: (_) => setState(() {}),
                  decoration: InputDecoration(
                    labelText: 'Rechercher une tâche',
                    prefixIcon: const Icon(Icons.search),
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'Effacer la recherche',
                            icon: const Icon(Icons.close),
                            onPressed: () => setState(_search.clear),
                          ),
                  ),
                ),
                const SizedBox(height: FkSpacing.sm + 4),
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.sm,
                  children: [
                    for (final status in TaskStatus.values)
                      FilterChip(
                        label: Text(status.label),
                        selected: _statuses.contains(status),
                        selectedColor: FkColors.forestSoft,
                        onSelected: (selected) => _toggle(status, selected),
                      ),
                    FilterChip(
                      key: const Key('tasks-filter-overdue'),
                      avatar: const Icon(Icons.alarm, size: 18),
                      label: const Text('En retard'),
                      selected: _overdueOnly,
                      selectedColor: FkColors.forestSoft,
                      onSelected: (selected) => setState(() => _overdueOnly = selected),
                    ),
                    if (canPreviewRecurrence)
                      OutlinedButton.icon(
                        key: const Key('tasks-recurrence-preview-button'),
                        onPressed: () => showTaskRecurrencePreviewDialog(
                          context,
                          organizationId: organizationId,
                          farm: singleFarm,
                          userId: currentUserId,
                        ),
                        icon: const Icon(Icons.event_repeat, size: 18),
                        label: const Text('Aperçu récurrence'),
                      ),
                    if (pendingSyncCount > 0)
                      FilledButton.icon(
                        key: const Key('tasks-report-sync-button'),
                        onPressed: syncUiState.syncing
                            ? null
                            : () => ref.read(taskReportSyncControllerProvider.notifier).syncPendingNow(),
                        icon: Icon(syncUiState.syncing ? Icons.sync : Icons.cloud_upload_outlined, size: 18),
                        label: Text(
                          syncUiState.syncing
                              ? 'Envoi en cours…'
                              : syncUiState.backendReachable
                              ? 'Envoyer ($pendingSyncCount en attente)'
                              : 'API indisponible — reprise auto ($pendingSyncCount)',
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: FkSpacing.md),
          AsyncValueView(
            value: tasksValue.whenData((tasks) => _filter(tasks, overdueIds)),
            onRetry: () => retryFromOrganization(ref, tasksProvider),
            isEmpty: (list) => list.isEmpty,
            empty: const EmptyView(
              title: 'Aucune tâche',
              message: 'Aucune tâche ne correspond à la recherche et aux filtres.',
              icon: Icons.task_alt,
            ),
            data: (tasks) => LayoutBuilder(
              builder: (context, constraints) => constraints.maxWidth >= 640
                  ? FkCard(
                      padding: EdgeInsets.zero,
                      child: TaskTable(
                        tasks: tasks,
                        farmLabel: farmLabel,
                        overdueTaskIds: overdueIds,
                        onOpenInstructions: (task) => showTaskInstructions(context, task),
                        reportDrafts: reportDrafts,
                        canEditReportDraft: canEditTask,
                        onOpenReportDraft: scopeReady ? openDraft : null,
                        canReviewReport: canReviewTask,
                        onOpenReportReview: canReviewReports && scopeReady ? openReview : null,
                        canOpenIssues: canOpenTaskIssues,
                        onOpenIssues: canUseIssues && scopeReady ? openIssues : null,
                      ),
                    )
                  : TaskCardList(
                      tasks: tasks,
                      farmLabel: farmLabel,
                      overdueTaskIds: overdueIds,
                      onOpenInstructions: (task) => showTaskInstructions(context, task),
                      reportDrafts: reportDrafts,
                      canEditReportDraft: canEditTask,
                      onOpenReportDraft: scopeReady ? openDraft : null,
                      canReviewReport: canReviewTask,
                      onOpenReportReview: canReviewReports && scopeReady ? openReview : null,
                      canOpenIssues: canOpenTaskIssues,
                      onOpenIssues: canUseIssues && scopeReady ? openIssues : null,
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
