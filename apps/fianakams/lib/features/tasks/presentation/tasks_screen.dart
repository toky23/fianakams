import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/page_scaffold.dart';
import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/state_views.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../farms/presentation/farm_selector.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_item.dart';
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

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<TaskItem> _filter(List<TaskItem> tasks) {
    final query = _search.text.trim().toLowerCase();
    return tasks
        .where((t) => _statuses.contains(t.status))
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
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: FkSpacing.md),
          AsyncValueView(
            value: ref.watch(tasksProvider).whenData(_filter),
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
                      child: TaskTable(tasks: tasks, farmLabel: farmLabel),
                    )
                  : TaskCardList(tasks: tasks, farmLabel: farmLabel),
            ),
          ),
        ],
      ),
    );
  }
}
