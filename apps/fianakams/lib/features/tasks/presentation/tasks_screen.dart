import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_item.dart';
import '../domain/task_overdue.dart';
import 'task_instructions_dialog.dart';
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
    final scope = ref.watch(farmScopeProvider).value;
    final farmLabel = scope != null && scope.isAll ? scope.farmName : null;
    final tasksValue = ref.watch(tasksProvider);
    final allTasks = tasksValue.value;
    // Sans périmètre ou sans liste chargée, rien n'est classé en retard.
    final overdueIds = scope == null || allTasks == null
        ? const <String>{}
        : overdueTaskIds(tasks: allTasks, farms: scope.farms.map((f) => f.farm), now: ref.watch(clockProvider)());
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
                      ),
                    )
                  : TaskCardList(
                      tasks: tasks,
                      farmLabel: farmLabel,
                      overdueTaskIds: overdueIds,
                      onOpenInstructions: (task) => showTaskInstructions(context, task),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
