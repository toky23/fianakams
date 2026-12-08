import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/api/json_source.dart';
import '../domain/task_item.dart';
import '../domain/task_recurrence_preview.dart';

class TasksRepository {
  TasksRepository(this._source);
  final JsonSource _source;

  Future<List<TaskItem>> listTasks(String organizationId, String farmId) async =>
      (await _source.getAll('/v1/organizations/$organizationId/farms/$farmId/tasks')).map(TaskItem.fromJson).toList();

  Future<TaskRecurrencePreview> previewMonthlyRecurrence(
    String organizationId,
    String farmId, {
    required int year,
    int anchorDay = 31,
  }) async {
    final json = await _source.get(
      '/v1/organizations/$organizationId/farms/$farmId/tasks/recurrence-preview',
      query: {'year': '$year', 'anchorDay': '$anchorDay'},
    );
    return TaskRecurrencePreview.fromJson(json);
  }
}

final tasksRepositoryProvider = Provider<TasksRepository>((ref) => TasksRepository(ref.watch(jsonSourceProvider)));
