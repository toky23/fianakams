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
  });

  factory AppNotification.fromJson(Map<String, dynamic> json) => AppNotification(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    farmId: json['farmId'] as String?,
    recipientUserId: json['recipientUserId'] as String,
    title: json['title'] as String,
    createdAt: DateTime.parse(json['createdAt'] as String),
    read: json['read'] as bool,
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
}
