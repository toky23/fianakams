import 'package:flutter/foundation.dart';

import '../../farms/domain/farm.dart';

enum TaskStatus {
  todo('À faire'),
  inProgress('En cours'),
  submitted('Soumise à validation'),
  done('Terminée'),
  cancelled('Annulée');

  const TaskStatus(this.label);
  final String label;

  bool get isOpen => this == todo || this == inProgress || this == submitted;

  static TaskStatus fromJson(String value) => switch (value) {
    'todo' => TaskStatus.todo,
    'in_progress' => TaskStatus.inProgress,
    'submitted' => TaskStatus.submitted,
    'done' => TaskStatus.done,
    'cancelled' => TaskStatus.cancelled,
    _ => throw FormatException('État de tâche inconnu : $value'),
  };
}

enum TaskPriority {
  low('Basse'),
  normal('Normale'),
  high('Haute');

  const TaskPriority(this.label);
  final String label;

  static TaskPriority fromJson(String value) => switch (value) {
    'low' => TaskPriority.low,
    'normal' => TaskPriority.normal,
    'high' => TaskPriority.high,
    _ => throw FormatException('Priorité inconnue : $value'),
  };
}

@immutable
class TaskItem {
  const TaskItem({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.activity,
    required this.title,
    required this.assigneeUserId,
    required this.localDate,
    required this.priority,
    required this.status,
    this.scheduledTime,
    this.estimatedMinutes,
    this.instructions,
    this.notes,
    this.openBlockingIssuesCount = 0,
    this.hasBlockingIssue = false,
  });

  factory TaskItem.fromJson(Map<String, dynamic> json) {
    final rawBlockingCount = json['openBlockingIssuesCount'];
    final blockingCount = rawBlockingCount is int && rawBlockingCount > 0 ? rawBlockingCount : 0;
    final hasBlocking = json['hasBlockingIssue'] == true || blockingCount > 0;
    return TaskItem(
      id: json['id'] as String,
      organizationId: json['organizationId'] as String,
      farmId: json['farmId'] as String,
      activity: _activityFromJson(json),
      title: json['title'] as String,
      assigneeUserId: json['assigneeUserId'] as String,
      localDate: json['localDate'] as String,
      priority: TaskPriority.fromJson(json['priority'] as String),
      status: TaskStatus.fromJson(json['status'] as String),
      scheduledTime: parseScheduledTime(json['scheduledTime']),
      estimatedMinutes: parseEstimatedMinutes(json['estimatedMinutes']),
      instructions: parseInstructions(json['instructions']),
      notes: parseNotes(json['notes']),
      openBlockingIssuesCount: blockingCount,
      hasBlockingIssue: hasBlocking,
    );
  }

  /// Le contrat exige la clé `activity` mais autorise `null` (tâche sans activité).
  /// Clé absente : [FormatException] ; `null` : pas d'activité (jamais inventée) ;
  /// texte : l'une des neuf activités exactes de [_taskActivityFromText], sinon [FormatException] ;
  /// valeur non textuelle : erreur de type. Aucune valeur n'est ramenée à une activité agricole.
  static Activity? _activityFromJson(Map<String, dynamic> json) {
    if (!json.containsKey('activity')) {
      throw const FormatException("Champ « activity » absent d'une tâche");
    }
    final value = json['activity'];
    return value == null ? null : _taskActivityFromText(value as String);
  }

  final String id;
  final String organizationId;
  final String farmId;

  /// `null` : tâche sans activité, valeur admise par le contrat.
  final Activity? activity;
  final String title;
  final String assigneeUserId;

  /// Date métier `YYYY-MM-DD` dans le fuseau de l'exploitation.
  final String localDate;
  final TaskPriority priority;
  final TaskStatus status;

  /// Heure locale du site `HH:MM` (24 h), telle que reçue, sans conversion de fuseau.
  /// `null` : champ absent, nul ou au format invalide (ignoré, jamais inventé).
  final String? scheduledTime;

  /// Durée estimée en minutes (1 à 1440). `null` : champ absent, nul ou invalide.
  final int? estimatedMinutes;

  /// Consignes en lecture seule, telles que reçues. `null` : champ absent, nul, vide, blanc ou de type
  /// invalide (ignoré, jamais inventé). Uniquement destiné au détail d'une tâche sélectionnée.
  final String? instructions;

  /// Consignes complémentaires (`notes`) en lecture seule, telles que reçues. `null` : champ absent, nul, vide,
  /// blanc, non textuel ou de plus de [taskNotesMaxLength] caractères (ignoré, jamais tronqué ni inventé).
  /// Uniquement destiné au détail d'une tâche sélectionnée.
  final String? notes;

  /// Nombre de signalements bloquants encore ouverts sur la tâche (visible selon le rôle autorisé).
  final int openBlockingIssuesCount;

  /// Vrai lorsqu'au moins un signalement bloquant est encore ouvert sur la tâche.
  final bool hasBlockingIssue;

  /// Vrai si la tâche a des consignes et/ou des consignes complémentaires à afficher dans son détail.
  bool get hasInstructionDetails => instructions != null || notes != null;

  /// Retard : tâche encore ouverte dont la date civile est strictement antérieure à [today], date civile
  /// de la ferme de la tâche. Même règle que `isOverdueOn` du modèle de production voisin ; l'heure prévue
  /// n'intervient jamais. Une date de tâche ou un [today] qui n'est pas une date civile `YYYY-MM-DD`
  /// valide ne classe jamais la tâche en retard.
  bool isOverdueOn(String today) =>
      status.isOpen && isCalendarDate(localDate) && isCalendarDate(today) && localDate.compareTo(today) < 0;
}

/// Activités admises sur une tâche : les neuf valeurs exactes du contrat (casse et espaces compris).
/// Tout autre texte, [Activity.unknown] compris, est refusé : une tâche n'a jamais d'activité « inconnue ».
Activity _taskActivityFromText(String value) => switch (value) {
  'crops' => Activity.crops,
  'poultry' => Activity.poultry,
  'pigs' => Activity.pigs,
  'construction' => Activity.construction,
  'lodging' => Activity.lodging,
  'rental' => Activity.rental,
  'event' => Activity.event,
  'catering' => Activity.catering,
  'leisure' => Activity.leisure,
  _ => throw FormatException('Activité de tâche inconnue : $value'),
};

final _datePattern = RegExp(r'^(\d{4})-(\d{2})-(\d{2})$');

/// Date civile `YYYY-MM-DD` stricte et existante (2026-02-30 ou 2026-13-01 sont refusées).
bool isCalendarDate(String value) {
  final match = _datePattern.firstMatch(value);
  if (match == null) return false;
  final year = int.parse(match[1]!);
  final month = int.parse(match[2]!);
  final day = int.parse(match[3]!);
  if (year < 1) return false;
  final date = DateTime.utc(year, month, day);
  return date.year == year && date.month == month && date.day == day;
}

final _clockPattern = RegExp(r'^([01]\d|2[0-3]):[0-5]\d$');

/// Champ optionnel `scheduledTime` : `HH:MM` strict, sinon `null` sans faire échouer la tâche.
String? parseScheduledTime(Object? value) => value is String && _clockPattern.hasMatch(value) ? value : null;

/// Champ optionnel `estimatedMinutes` : entier de 1 à 1440, sinon `null` sans faire échouer la tâche.
int? parseEstimatedMinutes(Object? value) => value is int && value >= 1 && value <= 1440 ? value : null;

/// Champ optionnel `instructions` : texte non blanc conservé tel que reçu (retours à la ligne compris),
/// sinon `null` sans faire échouer la tâche.
String? parseInstructions(Object? value) => value is String && value.trim().isNotEmpty ? value : null;

/// Longueur maximale des consignes complémentaires, en caractères Unicode (points de code), comme le contrat.
const taskNotesMaxLength = 2000;

/// Champ optionnel `notes` : texte non blanc d'au plus [taskNotesMaxLength] caractères, conservé tel que reçu
/// (retours à la ligne et espaces compris), sinon `null` sans faire échouer la tâche.
String? parseNotes(Object? value) =>
    value is String && value.trim().isNotEmpty && value.runes.length <= taskNotesMaxLength ? value : null;
