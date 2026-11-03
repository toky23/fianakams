import 'dart:math' as math;

import '../domain/local_time.dart';

typedef Json = Map<String, dynamic>;

/// Portage de `backend/src/modules/weather` (adaptateur de démonstration et règles).

const demoWeatherProvider = {'id': 'demo', 'name': 'Données météo fictives (démonstration)', 'attribution': null};

const weatherUnits = {'temperature': '°C', 'precipitation': 'mm', 'wind': 'km/h', 'humidity': '%', 'probability': '%'};

String _iso(DateTime instant) => instant.toUtc().toIso8601String();

/// Matérialise un jeu exprimé en décalages relatifs à l'instant de la requête.
Json materializeDemoSnapshot(
  Json entry, {
  required String latitude,
  required String longitude,
  required String timezone,
  required DateTime now,
}) {
  final fetchedAt = now.toUtc().subtract(Duration(minutes: entry['fetchedMinutesAgo'] as int));
  final hourBase = DateTime.utc(fetchedAt.year, fetchedAt.month, fetchedAt.day, fetchedAt.hour);
  final baseDate = localDateIn(timezone, fetchedAt);
  final observation = entry['observation'] as Json?;
  return {
    'provider': demoWeatherProvider,
    'isDemo': true,
    'latitude': latitude,
    'longitude': longitude,
    'timezone': timezone,
    'fetchedAt': _iso(fetchedAt),
    'issuedAt': null,
    'expiresAt': _iso(fetchedAt.add(Duration(minutes: entry['ttlMinutes'] as int))),
    'units': weatherUnits,
    'observation': observation == null
        ? null
        : {
            'observedAt': _iso(now.toUtc().subtract(Duration(minutes: observation['minutesAgo'] as int))),
            for (final key in ['temperatureC', 'humidityPct', 'windKmh', 'precipitationMm']) key: observation[key],
          },
    'hourly': [
      for (final h in (entry['hourly'] as List).cast<Json>())
        {
          'validAt': _iso(hourBase.add(Duration(hours: h['inHours'] as int))),
          for (final e in h.entries)
            if (e.key != 'inHours') e.key: e.value,
        },
    ],
    'daily': [
      for (final d in (entry['daily'] as List).cast<Json>())
        {
          'date': addDaysToLocalDate(baseDate, d['inDays'] as int),
          for (final e in d.entries)
            if (e.key != 'inDays') e.key: e.value,
        },
    ],
  };
}

/// Évaluée à l'instant d'usage : une copie expirée est périmée, même servie d'un cache.
String weatherFreshnessAt(Json snapshot, DateTime now) =>
    DateTime.parse(snapshot['expiresAt'] as String).isAfter(now) ? 'fresh' : 'stale';

const _variableLabels = {
  'daily.precipitationMm': 'pluie journalière',
  'daily.precipitationProbabilityPct': 'probabilité de pluie',
  'daily.temperatureMaxC': 'température extérieure maximale',
  'daily.temperatureMinC': 'température extérieure minimale',
  'daily.windMaxKmh': 'vent maximal',
  'hourly.precipitationMm': 'pluie horaire',
  'hourly.temperatureC': 'température extérieure',
  'hourly.windKmh': 'vent',
};

const _operatorLabels = {'gte': '≥', 'gt': '>', 'lte': '≤', 'lt': '<'};
const _openTaskStatuses = {'todo', 'in_progress', 'submitted'};

bool _matches(Json rule, num value) {
  final threshold = rule['threshold'] as num;
  return switch (rule['operator']) {
    'gte' => value >= threshold,
    'gt' => value > threshold,
    'lte' => value <= threshold,
    'lt' => value < threshold,
    _ => false,
  };
}

String _number(num value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();

List<({String date, num value})> _candidates(Json rule, Json snapshot, DateTime now) {
  final horizonEnd = now.add(Duration(hours: rule['horizonHours'] as int));
  final [scope, field] = (rule['variable'] as String).split('.');
  final timezone = snapshot['timezone'] as String;
  if (scope == 'daily') {
    final first = localDateIn(timezone, now);
    final last = localDateIn(timezone, horizonEnd);
    return [
      for (final d in (snapshot['daily'] as List).cast<Json>())
        if ((d['date'] as String).compareTo(first) >= 0 &&
            (d['date'] as String).compareTo(last) <= 0 &&
            d[field] is num)
          (date: d['date'] as String, value: d[field] as num),
    ];
  }
  return [
    for (final h in (snapshot['hourly'] as List).cast<Json>())
      if (h[field] is num)
        if (DateTime.parse(h['validAt'] as String) case final at when !at.isBefore(now) && !at.isAfter(horizonEnd))
          (date: localDateIn(timezone, at), value: h[field] as num),
  ];
}

/// Règles déterministes : seules les règles actives et validées s'appliquent, jamais
/// sur une copie périmée. Le résultat est une liste de suggestions à examiner.
List<Json> evaluateWeatherRules({
  required String farmId,
  required List<Json> rules,
  required Json snapshot,
  required List<Json> tasks,
  required DateTime now,
  List<({String id, String ruleId, DateTime createdAt})> recent = const [],
}) {
  if (weatherFreshnessAt(snapshot, now) == 'stale') return const [];
  final suggestions = <Json>[];
  for (final rule in rules) {
    if (rule['farmId'] != farmId || rule['status'] != 'active' || rule['validatedBy'] == null) continue;
    final hits = _candidates(rule, snapshot, now).where((c) => _matches(rule, c.value)).toList();
    if (hits.isEmpty) continue;

    final dates = hits.map((h) => h.date).toSet().toList()..sort();
    final startDate = dates.first;
    final endDate = dates.last;
    final id = '$farmId:${rule['id']}:$startDate';
    final minInterval = Duration(hours: rule['minIntervalHours'] as int);
    final tooSoon = recent.any(
      (r) => r.id == id || (r.ruleId == rule['id'] && now.difference(r.createdAt) < minInterval),
    );
    if (tooSoon) continue;

    final values = hits.map((h) => h.value);
    final forecast = (rule['operator'] as String).startsWith('g') ? values.reduce(math.max) : values.reduce(math.min);
    final related = [
      for (final t in tasks)
        if (t['farmId'] == farmId &&
            t['activity'] == rule['activity'] &&
            _openTaskStatuses.contains(t['status']) &&
            (t['localDate'] as String).compareTo(endDate) <= 0)
          t['id'] as String,
    ];
    final period = startDate == endDate ? 'le $startDate' : 'du $startDate au $endDate';
    final unit = rule['unit'] as String;
    final notes = [
      'Prévision de ${_variableLabels[rule['variable']]} : ${_number(forecast)} $unit $period '
          '(seuil ${_operatorLabels[rule['operator']]} ${_number(rule['threshold'] as num)} $unit).',
      'Suggestion à examiner par le responsable ; aucune tâche n’est déplacée ni annulée automatiquement.',
      if (rule['activity'] == 'poultry')
        'Prévision extérieure : elle ne mesure pas les conditions à l’intérieur du poulailler.',
      if (rule['isExampleThreshold'] == true) 'Seuil d’exemple non validé agronomiquement ni vétérinairement.',
      if (snapshot['isDemo'] == true) 'Données météo fictives.',
    ];
    suggestions.add({
      'id': id,
      'ruleId': rule['id'],
      'farmId': farmId,
      'activity': rule['activity'],
      'label': rule['label'],
      'variable': rule['variable'],
      'operator': rule['operator'],
      'threshold': rule['threshold'],
      'unit': unit,
      'forecastValue': forecast,
      'window': {'startDate': startDate, 'endDate': endDate},
      'relatedTaskIds': related,
      'explanation': notes.join(' '),
      'isDemo': snapshot['isDemo'],
      'isExampleThreshold': rule['isExampleThreshold'],
      'status': 'pending_review',
      'basedOn': {
        'providerId': (snapshot['provider'] as Json)['id'],
        'fetchedAt': snapshot['fetchedAt'],
        'expiresAt': snapshot['expiresAt'],
      },
    });
  }
  return suggestions;
}
