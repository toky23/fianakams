import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../farms/presentation/farm_providers.dart';
import '../data/tasks_repository.dart';
import '../domain/task_item.dart';

/// Tâches du périmètre, par date prévue puis identifiant (stable entre fermes).
final tasksProvider = FutureProvider<List<TaskItem>>((ref) async {
  final tasks = await collectForScope(ref, ref.watch(tasksRepositoryProvider).listTasks);
  return tasks..sort((a, b) {
    final byDate = a.localDate.compareTo(b.localDate);
    return byDate != 0 ? byDate : a.id.compareTo(b.id);
  });
});
