import 'package:flutter/foundation.dart';

@immutable
class AppNotification {
  const AppNotification({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.recipientUserId,
    required this.title,
    required this.createdAt,
    required this.read,
    this.taskId,
    this.kind,
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    farmId: json['farmId'] as String?,
    recipientUserId: json['recipientUserId'] as String,
    title: json['title'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    read: json['read'] as bool,
    taskId: json['taskId'] as String?,
    kind: json['kind'] as String?,
  );

  final String id;
  final String organizationId;

  /// Ferme concernée ; `null` pour une notification d'entreprise.
  final String? farmId;
  final String recipientUserId;
  final String title;

  /// Horodatage UTC.
  final DateTime createdAt;
  final bool read;

  /// Identifiant de la tâche concernée (présent uniquement sur les alertes de signalement en API locale).
  final String? taskId;

  /// Catégorie interne facultative (`task_issue` pour les alertes de signalement).
  final String? kind;

  bool get isTaskIssueAlert => kind == 'task_issue' && taskId != null && farmId != null;
}
