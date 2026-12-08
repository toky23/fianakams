import 'package:flutter/foundation.dart';

/// Une date prévue dans l'aperçu d'une série mensuelle (lecture seule, données fictives).
@immutable
class TaskRecurrenceOccurrence {
  const TaskRecurrenceOccurrence({
    required this.localDate,
    required this.month,
    required this.day,
    required this.clamped,
  });

  final String localDate;
  final int month;
  final int day;
  final bool clamped;

  factory TaskRecurrenceOccurrence.fromJson(Map<String, dynamic> json) => TaskRecurrenceOccurrence(
    localDate: json['localDate'] as String,
    month: json['month'] as int,
    day: json['day'] as int,
    clamped: json['clamped'] as bool,
  );
}

/// Aperçu en lecture seule des prochaines occurrences d'une série mensuelle ancrée.
@immutable
class TaskRecurrencePreview {
  const TaskRecurrencePreview({
    required this.farmId,
    required this.farmName,
    required this.timezone,
    required this.title,
    required this.anchorDay,
    required this.year,
    required this.isLeapYear,
    required this.occurrences,
  });

  final String farmId;
  final String farmName;
  final String timezone;
  final String title;
  final int anchorDay;
  final int year;
  final bool isLeapYear;
  final List<TaskRecurrenceOccurrence> occurrences;

  factory TaskRecurrencePreview.fromJson(Map<String, dynamic> json) => TaskRecurrencePreview(
    farmId: json['farmId'] as String,
    farmName: json['farmName'] as String,
    timezone: json['timezone'] as String,
    title: json['title'] as String,
    anchorDay: json['anchorDay'] as int,
    year: json['year'] as int,
    isLeapYear: json['isLeapYear'] as bool,
    occurrences: [
      for (final item in (json['occurrences'] as List).cast<Map<String, dynamic>>())
        TaskRecurrenceOccurrence.fromJson(item),
    ],
  );
}
