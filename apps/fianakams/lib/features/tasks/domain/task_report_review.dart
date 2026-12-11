import 'package:flutter/foundation.dart';

/// Longueur maximale (en points de code Unicode) d'un motif de validation ou de correction.
const taskReportReviewNoteMaxLength = 2000;

enum TaskReportValidationStatus {
  submitted('submitted', 'Soumis à validation'),
  validated('validated', 'Validé'),
  rejected('rejected', 'Correction demandée');

  const TaskReportValidationStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static TaskReportValidationStatus fromJson(String value) => switch (value) {
    'submitted' => TaskReportValidationStatus.submitted,
    'validated' => TaskReportValidationStatus.validated,
    'rejected' => TaskReportValidationStatus.rejected,
    _ => throw FormatException('Statut de validation inconnu : $value'),
  };
}

enum ServerTaskReportPhotoStatus {
  pendingUpload('pending_upload', 'En attente de transfert'),
  ready('ready', 'Confirmée'),
  rejected('rejected', 'Rejetée');

  const ServerTaskReportPhotoStatus(this.apiValue, this.label);
  final String apiValue;
  final String label;

  static ServerTaskReportPhotoStatus fromJson(String value) => switch (value) {
    'pending_upload' => ServerTaskReportPhotoStatus.pendingUpload,
    'ready' => ServerTaskReportPhotoStatus.ready,
    'rejected' => ServerTaskReportPhotoStatus.rejected,
    _ => throw FormatException('Statut photo inconnu : $value'),
  };
}

/// Métadonnées d'une pièce jointe photo côté serveur (aucune URL publique ni contenu binaire exposé).
@immutable
class ServerTaskReportPhoto {
  const ServerTaskReportPhoto({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.status,
  });

  factory ServerTaskReportPhoto.fromJson(Map<String, dynamic> json) => ServerTaskReportPhoto(
    id: json['id'] as String,
    fileName: json['fileName'] as String,
    mimeType: json['mimeType'] as String,
    sizeBytes: json['sizeBytes'] as int,
    status: ServerTaskReportPhotoStatus.fromJson(json['status'] as String),
  );

  final String id;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final ServerTaskReportPhotoStatus status;
}

/// Instantané immuable d'une révision précédente retournée pour correction.
@immutable
class ServerTaskReportRevision {
  const ServerTaskReportRevision({
    required this.id,
    required this.revision,
    required this.authorUserId,
    required this.comment,
    required this.quantityNote,
    required this.photos,
    required this.validationStatus,
    required this.submittedAt,
    required this.reviewedByUserId,
    required this.reviewedAt,
    required this.reviewNote,
  });

  factory ServerTaskReportRevision.fromJson(Map<String, dynamic> json) => ServerTaskReportRevision(
    id: json['id'] as String,
    revision: json['revision'] as int,
    authorUserId: json['authorUserId'] as String,
    comment: json['comment'] as String,
    quantityNote: json['quantityNote'] as String?,
    photos: (json['photos'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ServerTaskReportPhoto.fromJson)
        .toList(growable: false),
    validationStatus: TaskReportValidationStatus.fromJson(json['validationStatus'] as String),
    submittedAt: DateTime.parse(json['submittedAt'] as String),
    reviewedByUserId: json['reviewedByUserId'] as String,
    reviewedAt: DateTime.parse(json['reviewedAt'] as String),
    reviewNote: json['reviewNote'] as String,
  );

  final String id;
  final int revision;
  final String authorUserId;
  final String comment;
  final String? quantityNote;
  final List<ServerTaskReportPhoto> photos;
  final TaskReportValidationStatus validationStatus;
  final DateTime submittedAt;
  final String reviewedByUserId;
  final DateTime reviewedAt;
  final String reviewNote;
}

/// Compte rendu soumis sur le serveur et décision éventuelle du responsable.
@immutable
class ServerTaskReport {
  const ServerTaskReport({
    required this.id,
    this.revision = 1,
    required this.organizationId,
    required this.farmId,
    required this.taskId,
    required this.authorUserId,
    required this.comment,
    required this.quantityNote,
    required this.photos,
    required this.validationStatus,
    required this.submittedAt,
    required this.reviewedByUserId,
    required this.reviewedAt,
    required this.reviewNote,
    this.previousRevisions = const [],
  });

  factory ServerTaskReport.fromJson(Map<String, dynamic> json) => ServerTaskReport(
    id: json['id'] as String,
    revision: json['revision'] as int? ?? 1,
    organizationId: json['organizationId'] as String,
    farmId: json['farmId'] as String,
    taskId: json['taskId'] as String,
    authorUserId: json['authorUserId'] as String,
    comment: json['comment'] as String,
    quantityNote: json['quantityNote'] as String?,
    photos: (json['photos'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ServerTaskReportPhoto.fromJson)
        .toList(growable: false),
    validationStatus: TaskReportValidationStatus.fromJson(json['validationStatus'] as String),
    submittedAt: DateTime.parse(json['submittedAt'] as String),
    reviewedByUserId: json['reviewedByUserId'] as String?,
    reviewedAt: json['reviewedAt'] == null ? null : DateTime.parse(json['reviewedAt'] as String),
    reviewNote: json['reviewNote'] as String?,
    previousRevisions: (json['previousRevisions'] as List<dynamic>? ?? const [])
        .cast<Map<String, dynamic>>()
        .map(ServerTaskReportRevision.fromJson)
        .toList(growable: false),
  );

  final String id;
  final int revision;
  final String organizationId;
  final String farmId;
  final String taskId;
  final String authorUserId;
  final String comment;
  final String? quantityNote;
  final List<ServerTaskReportPhoto> photos;
  final TaskReportValidationStatus validationStatus;
  final DateTime submittedAt;
  final String? reviewedByUserId;
  final DateTime? reviewedAt;
  final String? reviewNote;
  final List<ServerTaskReportRevision> previousRevisions;

  /// Vrai si au moins une photo n'est pas encore confirmée (`ready`).
  bool get hasPendingPhotos => photos.any((p) => p.status != ServerTaskReportPhotoStatus.ready);

  /// Vrai si le responsable peut valider ce compte rendu maintenant.
  bool get canBeValidated => validationStatus == TaskReportValidationStatus.submitted && !hasPendingPhotos;

  /// Vrai si le responsable peut encore prendre une décision (valider ou demander une correction).
  bool get isAwaitingReview => validationStatus == TaskReportValidationStatus.submitted;
}

/// Valide le motif d'une décision avant appel réseau. Retourne `null` si valide, sinon le message français.
String? validateTaskReportReviewNote({required TaskReportValidationStatus decision, required String rawNote}) {
  if (rawNote.runes.length > taskReportReviewNoteMaxLength) {
    return 'Maximum $taskReportReviewNoteMaxLength caractères.';
  }
  if (decision == TaskReportValidationStatus.rejected && rawNote.trim().isEmpty) {
    return 'Un motif est obligatoire pour demander une correction.';
  }
  return null;
}
