import 'package:flutter/foundation.dart';

const taskIssueDescriptionMaxLength = 2000;
const taskIssueNoteMaxLength = 2000;

enum TaskIssueSeverity {
  low('low', 'Faible'),
  medium('medium', 'Moyenne'),
  high('high', 'Élevée'),
  critical('critical', 'Critique');

  const TaskIssueSeverity(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static TaskIssueSeverity fromJson(String value) => switch (value) {
    'low' => TaskIssueSeverity.low,
    'medium' => TaskIssueSeverity.medium,
    'high' => TaskIssueSeverity.high,
    'critical' => TaskIssueSeverity.critical,
    _ => throw FormatException('Gravité de signalement inconnue : $value'),
  };
}

enum TaskIssueStatus {
  open('open', 'Ouvert'),
  inProgress('in_progress', 'En traitement'),
  resolved('resolved', 'Résolu');

  const TaskIssueStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static TaskIssueStatus fromJson(String value) => switch (value) {
    'open' => TaskIssueStatus.open,
    'in_progress' => TaskIssueStatus.inProgress,
    'resolved' => TaskIssueStatus.resolved,
    _ => throw FormatException('État de signalement inconnu : $value'),
  };
}

@immutable
class TaskIssueHistoryEntry {
  const TaskIssueHistoryEntry({
    required this.status,
    required this.changedByUserId,
    required this.changedAt,
    required this.note,
  });

  factory TaskIssueHistoryEntry.fromJson(Map<String, dynamic> json) => TaskIssueHistoryEntry(
    status: TaskIssueStatus.fromJson(json['status'] as String),
    changedByUserId: json['changedByUserId'] as String,
    changedAt: DateTime.parse(json['changedAt'] as String),
    note: json['note'] as String?,
  );

  final TaskIssueStatus status;
  final String changedByUserId;
  final DateTime changedAt;
  final String? note;
}

@immutable
class TaskIssue {
  const TaskIssue({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.taskId,
    required this.authorUserId,
    required this.description,
    required this.severity,
    required this.isBlocking,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    required this.handledByUserId,
    required this.resolvedAt,
    required this.history,
  });

  factory TaskIssue.fromJson(Map<String, dynamic> json) {
    final rawHistory = json['history'];
    if (rawHistory is! List) {
      throw const FormatException('Historique de signalement invalide.');
    }
    return TaskIssue(
      id: json['id'] as String,
      organizationId: json['organizationId'] as String,
      farmId: json['farmId'] as String,
      taskId: json['taskId'] as String,
      authorUserId: json['authorUserId'] as String,
      description: json['description'] as String,
      severity: TaskIssueSeverity.fromJson(json['severity'] as String),
      isBlocking: json['isBlocking'] as bool,
      status: TaskIssueStatus.fromJson(json['status'] as String),
      createdAt: DateTime.parse(json['createdAt'] as String),
      updatedAt: DateTime.parse(json['updatedAt'] as String),
      handledByUserId: json['handledByUserId'] as String?,
      resolvedAt: json['resolvedAt'] == null ? null : DateTime.parse(json['resolvedAt'] as String),
      history: rawHistory.whereType<Map<String, dynamic>>().map(TaskIssueHistoryEntry.fromJson).toList(),
    );
  }

  final String id;
  final String organizationId;
  final String farmId;
  final String taskId;
  final String authorUserId;
  final String description;
  final TaskIssueSeverity severity;
  final bool isBlocking;
  final TaskIssueStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? handledByUserId;
  final DateTime? resolvedAt;
  final List<TaskIssueHistoryEntry> history;

  bool get isOpen => status != TaskIssueStatus.resolved;
}

String? validateTaskIssueDescription(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) {
    return 'Veuillez décrire le souci rencontré.';
  }
  if (trimmed.runes.length > taskIssueDescriptionMaxLength) {
    return 'La description ne peut pas dépasser $taskIssueDescriptionMaxLength caractères.';
  }
  return null;
}

String? validateTaskIssueNote(String raw) {
  final trimmed = raw.trim();
  if (trimmed.runes.length > taskIssueNoteMaxLength) {
    return 'La note ne peut pas dépasser $taskIssueNoteMaxLength caractères.';
  }
  return null;
}
