import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/task_item.dart';

class TasksRepository {
  TasksRepository(this._source);
  final JsonSource _source;

  Future<List<TaskItem>> listTasks(String organizationId, String farmId) async =>
      (await _source.getAll('/v1/organizations/$organizationId/farms/$farmId/tasks')).map(TaskItem.fromJson).toList();
}

final tasksRepositoryProvider = Provider<TasksRepository>((ref) => TasksRepository(ref.watch(jsonSourceProvider)));
