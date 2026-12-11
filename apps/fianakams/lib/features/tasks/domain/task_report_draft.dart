import 'package:flutter/foundation.dart';

import 'task_item.dart';

/// Longueur maximale, en caractères Unicode, du commentaire d'un brouillon de compte rendu.
const taskReportCommentMaxLength = 2000;

/// Longueur maximale, en caractères Unicode, de la quantité observée (champ facultatif).
const taskReportQuantityMaxLength = 200;

/// Taille maximale d'une photo jointe en V1 (10 Mo, conforme aux spécifications techniques).
const taskReportMaxPhotoBytes = 10 * 1024 * 1024;

/// Nombre maximal de photos en attente par brouillon local.
const taskReportMaxPhotosPerDraft = 5;

/// Types MIME photo admis en V1 pour les comptes rendus de tâche.
const taskReportAllowedPhotoMimeTypes = {'image/jpeg', 'image/png'};

/// État local d'un brouillon de compte rendu.
///
/// En mode local sans API, un brouillon reste uniquement `localDraft`.
/// En mode `localApi` (et jamais en production `remote` tant que l'API AWS n'est pas branchée),
/// il peut être mis en attente d'envoi (`queued`), transféré (`syncing`), puis marqué `synced`
/// uniquement après confirmation serveur de toutes ses photos.
enum TaskReportLocalStatus {
  localDraft('Brouillon local · sur appareil, non envoyé', 'Brouillon local'),
  queued('En attente de connexion · prêt à envoyer', 'En attente d’envoi'),
  syncing('Envoi en cours vers l’API locale…', 'Envoi en cours'),
  synced('Envoyé · photos confirmées', 'Envoyé'),
  syncFailed('Échec d’envoi · action requise', 'Échec d’envoi');

  const TaskReportLocalStatus(this.detailLabel, this.shortLabel);

  final String detailLabel;
  final String shortLabel;

  static TaskReportLocalStatus fromStorage(String value) => switch (value) {
    'local_draft' => TaskReportLocalStatus.localDraft,
    'queued' => TaskReportLocalStatus.queued,
    'syncing' => TaskReportLocalStatus.syncing,
    'synced' => TaskReportLocalStatus.synced,
    'sync_failed' => TaskReportLocalStatus.syncFailed,
    _ => TaskReportLocalStatus.localDraft,
  };

  String get storageValue => switch (this) {
    TaskReportLocalStatus.localDraft => 'local_draft',
    TaskReportLocalStatus.queued => 'queued',
    TaskReportLocalStatus.syncing => 'syncing',
    TaskReportLocalStatus.synced => 'synced',
    TaskReportLocalStatus.syncFailed => 'sync_failed',
  };
}

/// État local d'une photo jointe à un brouillon de compte rendu.
enum PendingPhotoStatus {
  pendingUpload('Photo fictive · sur appareil, non envoyée'),
  uploaded('Photo transférée · confirmation en attente'),
  confirmed('Photo confirmée');

  const PendingPhotoStatus(this.label);
  final String label;

  static PendingPhotoStatus fromStorage(String value) => switch (value) {
    'pending_upload' => PendingPhotoStatus.pendingUpload,
    'uploaded' => PendingPhotoStatus.uploaded,
    'confirmed' => PendingPhotoStatus.confirmed,
    _ => PendingPhotoStatus.pendingUpload,
  };

  String get storageValue => switch (this) {
    PendingPhotoStatus.pendingUpload => 'pending_upload',
    PendingPhotoStatus.uploaded => 'uploaded',
    PendingPhotoStatus.confirmed => 'confirmed',
  };
}

/// Photo conservée localement dans l'attente d'un futur envoi.
@immutable
class PendingTaskPhoto {
  const PendingTaskPhoto({
    required this.id,
    required this.fileName,
    required this.mimeType,
    required this.sizeBytes,
    required this.bytes,
    required this.status,
    required this.createdAt,
  });

  final String id;
  final String fileName;
  final String mimeType;
  final int sizeBytes;
  final Uint8List bytes;
  final PendingPhotoStatus status;
  final DateTime createdAt;
}

/// Brouillon local de compte rendu de tâche, strictement rattaché au compte (`userId`),
/// à l'entreprise (`organizationId`), à la ferme (`farmId`) et à la tâche (`taskId`).
@immutable
class TaskReportDraft {
  const TaskReportDraft({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.taskId,
    required this.userId,
    required this.comment,
    required this.quantityNote,
    required this.status,
    required this.photos,
    required this.createdAt,
    required this.updatedAt,
    this.idempotencyKey,
    this.serverReportId,
    this.lastSyncError,
    this.previousRevision,
  });

  final String id;
  final String organizationId;
  final String farmId;
  final String taskId;
  final String userId;
  final String comment;
  final String? quantityNote;
  final TaskReportLocalStatus status;
  final List<PendingTaskPhoto> photos;
  final DateTime createdAt;
  final DateTime updatedAt;
  final String? idempotencyKey;
  final String? serverReportId;
  final String? lastSyncError;
  final int? previousRevision;

  /// Vrai uniquement quand toutes les photos jointes ont été confirmées côté serveur.
  bool get allPhotosConfirmed => photos.every((photo) => photo.status == PendingPhotoStatus.confirmed);

  /// Vrai si le brouillon doit être (re)synchronisé au retour de la connexion.
  bool get needsSync => status == TaskReportLocalStatus.queued || status == TaskReportLocalStatus.syncing;

  /// Vrai si le brouillon peut encore être modifié localement (uniquement avant la première mise en file).
  bool get isEditable => status == TaskReportLocalStatus.localDraft && idempotencyKey == null && serverReportId == null;

  /// Vrai uniquement si ce brouillon appartient exactement à la tâche, la ferme,
  /// l'entreprise et le compte indiqués.
  bool matchesScope({required TaskItem task, required String? userId}) =>
      userId != null &&
      userId.isNotEmpty &&
      this.userId == userId &&
      organizationId == task.organizationId &&
      farmId == task.farmId &&
      taskId == task.id;
}

/// Filtre une table de brouillons pour ne conserver que ceux du périmètre actif
/// `(organizationId, userId, farmIds)`.
Map<String, TaskReportDraft> filterDraftsForScope(
  Map<String, TaskReportDraft> drafts, {
  required String? organizationId,
  required String? userId,
  required Set<String> farmIds,
}) {
  if (organizationId == null || userId == null || userId.isEmpty || farmIds.isEmpty || drafts.isEmpty) {
    return const {};
  }
  return {
    for (final entry in drafts.entries)
      if (entry.value.organizationId == organizationId &&
          entry.value.userId == userId &&
          farmIds.contains(entry.value.farmId) &&
          entry.key == entry.value.taskId)
        entry.key: entry.value,
  };
}

/// Seul le compte effectivement assigné à une tâche encore ouverte à la saisie (`todo` ou
/// `in_progress`) peut préparer un brouillon local de compte rendu.
///
/// Aucun élargissement de droits : sans identité fiable (`currentUserId == null`, par exemple
/// en mode connecté tant que le contrat ne renvoie pas l'identifiant du compte), ou sur une
/// tâche assignée à un autre membre, ou déjà soumise / terminée / annulée, l'édition est refusée.
bool canEditTaskReportDraft({required TaskItem task, required String? currentUserId}) {
  if (currentUserId == null || currentUserId.isEmpty) return false;
  if (task.assigneeUserId != currentUserId) return false;
  return task.status == TaskStatus.todo || task.status == TaskStatus.inProgress;
}

/// Vérifie la signature réelle, le type MIME et la taille d'une photo avant conservation locale.
/// Retourne un message d'erreur en français en cas de refus, ou `null` si valide.
String? validatePendingPhoto({required String fileName, required String mimeType, required Uint8List bytes}) {
  if (fileName.trim().isEmpty) {
    return 'Le nom de la photo est obligatoire.';
  }
  if (!taskReportAllowedPhotoMimeTypes.contains(mimeType)) {
    return 'Format non pris en charge : seules les photos JPEG et PNG sont acceptées.';
  }
  if (bytes.isEmpty) {
    return 'La photo est vide.';
  }
  if (bytes.length > taskReportMaxPhotoBytes) {
    return 'La photo dépasse la limite de 10 Mo.';
  }
  if (!_matchesSignature(mimeType, bytes)) {
    return 'Le contenu du fichier ne correspond pas à une image $mimeType valide.';
  }
  return null;
}

/// Valide les champs d'un brouillon local avant enregistrement.
/// Retourne une map `champ -> messages` vide si tout est valide.
Map<String, List<String>> validateTaskReportDraftInput({
  required String comment,
  String? quantityNote,
  required List<PendingTaskPhoto> photos,
}) {
  final errors = <String, List<String>>{};
  final trimmedComment = comment.trim();
  final trimmedQuantity = quantityNote?.trim() ?? '';

  if (trimmedComment.isEmpty && photos.isEmpty) {
    errors['comment'] = ['Saisissez un compte rendu ou joignez au moins une photo en attente.'];
  }
  if (comment.runes.length > taskReportCommentMaxLength) {
    errors['comment'] = ['Maximum $taskReportCommentMaxLength caractères.'];
  }
  if (trimmedQuantity.runes.length > taskReportQuantityMaxLength) {
    errors['quantityNote'] = ['Maximum $taskReportQuantityMaxLength caractères.'];
  }
  if (photos.length > taskReportMaxPhotosPerDraft) {
    errors['photos'] = ['Maximum $taskReportMaxPhotosPerDraft photos en attente par brouillon.'];
  } else {
    for (final photo in photos) {
      final error = validatePendingPhoto(fileName: photo.fileName, mimeType: photo.mimeType, bytes: photo.bytes);
      if (error != null) {
        errors['photos'] = [error];
        break;
      }
    }
  }
  return errors;
}

String formatAttachmentSize(int sizeBytes) {
  if (sizeBytes < 1024) return '$sizeBytes o';
  if (sizeBytes < 1024 * 1024) {
    final kb = sizeBytes / 1024;
    return '${kb.toStringAsFixed(kb >= 10 ? 0 : 1)} Ko';
  }
  final mb = sizeBytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} Mo';
}

bool _matchesSignature(String mimeType, Uint8List bytes) {
  if (mimeType == 'image/jpeg') {
    return bytes.length >= 3 && bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF;
  }
  if (mimeType == 'image/png') {
    return bytes.length >= 8 &&
        bytes[0] == 0x89 &&
        bytes[1] == 0x50 &&
        bytes[2] == 0x4E &&
        bytes[3] == 0x47 &&
        bytes[4] == 0x0D &&
        bytes[5] == 0x0A &&
        bytes[6] == 0x1A &&
        bytes[7] == 0x0A;
  }
  return false;
}
