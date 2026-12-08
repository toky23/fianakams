import 'dart:math' as math;

import '../errors/app_failure.dart';
import 'local_backend.dart';

/// Simulation locale en lecture seule de l'aperçu d'une série mensuelle ancrée
/// (ex. le 31), alignée sur `clampMonthlyDate` de `backend/src/modules/tasks/recurrence.ts`.
/// Utilisée uniquement par `LocalBackend` en mode démo local (aucun appel réseau,
/// aucune persistance).
class LocalRecurrencePreview {
  static const int minYear = 1900;
  static const int maxYear = 9999;

  /// Nombre de jours dans un mois civil (1..12), années bissextiles incluses.
  static int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

  /// Construit la réponse JSON fictive d'aperçu pour les mois demandés (janvier à avril par défaut).
  static Json build({
    required Json farm,
    required DateTime now,
    Map<String, String> query = const {},
  }) {
    final year = _parseInt(query['year'], fallback: now.year, min: minYear, max: maxYear, field: 'year');
    final anchorDay = _parseInt(query['anchorDay'], fallback: 31, min: 1, max: 31, field: 'anchorDay');
    final monthsCount = _parseInt(query['months'], fallback: 4, min: 1, max: 12, field: 'months');

    final isLeapYear = daysInMonth(year, 2) == 29;
    final occurrences = <Json>[
      for (var month = 1; month <= monthsCount; month++) _occurrence(year, month, anchorDay),
    ];

    return {
      'farmId': farm['id'] as String,
      'farmName': farm['name'] as String,
      'timezone': farm['timezone'] as String,
      'title': 'Relevé mensuel des compteurs (démo)',
      'frequency': 'monthly',
      'anchorDay': anchorDay,
      'year': year,
      'isLeapYear': isLeapYear,
      'occurrences': occurrences,
    };
  }

  static Json _occurrence(int year, int month, int anchorDay) {
    final maxDay = daysInMonth(year, month);
    final day = math.min(anchorDay, maxDay);
    final localDate =
        '${year.toString().padLeft(4, '0')}-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
    return {
      'localDate': localDate,
      'month': month,
      'day': day,
      'clamped': day < anchorDay,
    };
  }

  static int _parseInt(
    String? raw, {
    required int fallback,
    required int min,
    required int max,
    required String field,
  }) {
    if (raw == null || raw.isEmpty) return fallback;
    final value = int.tryParse(raw);
    if (value == null || value < min || value > max) {
      throw ValidationFailure(
        fieldErrors: {
          field: ['Valeur entière attendue entre $min et $max.'],
        },
      );
    }
    return value;
  }
}
