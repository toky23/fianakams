import 'package:flutter/foundation.dart';

import '../../farms/domain/farm.dart';

/// Nombre maximal d'échéances horaires affichées.
const maxUpcomingHourly = 6;

enum WeatherAvailability {
  available,
  noCoordinates,
  providerNotConfigured,
  providerError,
  quotaExceeded,
  coverageInsufficient;

  static WeatherAvailability fromJson(String value) => switch (value) {
    'available' => available,
    'no_coordinates' => noCoordinates,
    'provider_not_configured' => providerNotConfigured,
    'provider_error' => providerError,
    'quota_exceeded' => quotaExceeded,
    'coverage_insufficient' => coverageInsufficient,
    _ => throw FormatException('Disponibilité météo inconnue : $value'),
  };
}

/// État présenté : fictif, à jour, périmé, absent (pas de coordonnées) ou en erreur.
enum WeatherDisplayState {
  demo('Données de démonstration'),
  fresh('À jour'),
  stale('Périmée'),
  absent('Coordonnées absentes'),
  unconfigured('Fournisseur non configuré'),
  error('Erreur du fournisseur');

  const WeatherDisplayState(this.label);
  final String label;
}

@immutable
class WeatherObservation {
  const WeatherObservation({
    required this.observedAt,
    required this.temperatureC,
    required this.humidityPct,
    required this.windKmh,
    required this.precipitationMm,
  });

  factory WeatherObservation.fromJson(Map<String, dynamic> json) => WeatherObservation(
    observedAt: DateTime.parse(json['observedAt'] as String),
    temperatureC: (json['temperatureC'] as num?)?.toDouble(),
    humidityPct: (json['humidityPct'] as num?)?.toDouble(),
    windKmh: (json['windKmh'] as num?)?.toDouble(),
    precipitationMm: (json['precipitationMm'] as num?)?.toDouble(),
  );

  final DateTime observedAt;

  /// `null` quand le fournisseur ne donne pas la valeur (jamais remplacée par zéro).
  final double? temperatureC;
  final double? humidityPct;
  final double? windKmh;
  final double? precipitationMm;
}

@immutable
class DailyForecast {
  const DailyForecast({
    required this.date,
    required this.temperatureMinC,
    required this.temperatureMaxC,
    required this.precipitationMm,
    required this.precipitationProbabilityPct,
    required this.windMaxKmh,
  });

  factory DailyForecast.fromJson(Map<String, dynamic> json) => DailyForecast(
    date: json['date'] as String,
    temperatureMinC: (json['temperatureMinC'] as num?)?.toDouble(),
    temperatureMaxC: (json['temperatureMaxC'] as num?)?.toDouble(),
    precipitationMm: (json['precipitationMm'] as num?)?.toDouble(),
    precipitationProbabilityPct: (json['precipitationProbabilityPct'] as num?)?.toDouble(),
    windMaxKmh: (json['windMaxKmh'] as num?)?.toDouble(),
  );

  final String date;
  final double? temperatureMinC;
  final double? temperatureMaxC;
  final double? precipitationMm;
  final double? precipitationProbabilityPct;
  final double? windMaxKmh;
}

/// Échéance horaire de prévision (`HourlyForecast`). Toute valeur absente ou inutilisable reste `null`.
@immutable
class HourlyForecast {
  const HourlyForecast({
    required this.validAt,
    required this.temperatureC,
    required this.humidityPct,
    required this.windKmh,
    required this.precipitationMm,
    required this.precipitationProbabilityPct,
  });

  /// Instant d'échéance, toujours exprimé avec un décalage explicite (UTC ou ±hh:mm) : un horodatage sans
  /// fuseau est refusé plutôt qu'interprété selon le fuseau de l'appareil.
  final DateTime validAt;
  final double? temperatureC;
  final double? humidityPct;
  final double? windKmh;
  final double? precipitationMm;
  final double? precipitationProbabilityPct;

  static final _timestamp = RegExp(
    r'^(\d{4})-(\d{2})-(\d{2})[Tt](\d{2}):(\d{2})(?::(\d{2})(?:\.\d{1,9})?)?(?:[Zz]|[+-](\d{2}):(\d{2}))$',
  );

  /// Lecture stricte de l'horodatage ; `null` si absent, mal formé, sans décalage ou calendairement impossible.
  static DateTime? parseTimestamp(Object? raw) {
    if (raw is! String) return null;
    final m = _timestamp.firstMatch(raw);
    if (m == null) return null;
    int g(int i) => int.parse(m.group(i)!);
    final year = g(1), month = g(2), day = g(3), hour = g(4), minute = g(5);
    final second = m.group(6) == null ? 0 : g(6);
    final offsetHour = m.group(7) == null ? 0 : g(7);
    final offsetMinute = m.group(8) == null ? 0 : g(8);
    if (month < 1 || month > 12 || hour > 23 || minute > 59 || second > 59 || offsetHour > 23 || offsetMinute > 59) {
      return null;
    }
    if (DateTime.utc(year, month, day).day != day) return null;
    return DateTime.tryParse(raw)?.toUtc();
  }

  static double? _number(Object? value, {double min = double.negativeInfinity, double max = double.infinity}) {
    if (value is! num || !value.isFinite) return null;
    final number = value.toDouble();
    return number < min || number > max ? null : number;
  }

  /// `null` si l'échéance est inutilisable (élément non objet, horodatage invalide) : elle est alors ignorée.
  static HourlyForecast? tryParse(Object? json) {
    if (json is! Map) return null;
    final validAt = parseTimestamp(json['validAt']);
    if (validAt == null) return null;
    return HourlyForecast(
      validAt: validAt,
      temperatureC: _number(json['temperatureC']),
      humidityPct: _number(json['humidityPct'], min: 0, max: 100),
      windKmh: _number(json['windKmh'], min: 0),
      precipitationMm: _number(json['precipitationMm'], min: 0),
      precipitationProbabilityPct: _number(json['precipitationProbabilityPct'], min: 0, max: 100),
    );
  }

  /// Lecture tolérante : `hourly` absent, nul ou qui n'est pas une liste donne une liste vide, sans exception.
  static List<HourlyForecast> listFromJson(Object? raw) =>
      raw is List ? [for (final item in raw) ?tryParse(item)] : const [];
}

@immutable
class WeatherSnapshot {
  const WeatherSnapshot({
    required this.providerName,
    required this.attribution,
    required this.isDemo,
    required this.timezone,
    required this.fetchedAt,
    required this.expiresAt,
    required this.units,
    required this.observation,
    required this.daily,
    this.hourly = const [],
  });

  factory WeatherSnapshot.fromJson(Map<String, dynamic> json) {
    final provider = json['provider'] as Map<String, dynamic>;
    return WeatherSnapshot(
      providerName: provider['name'] as String,
      attribution: provider['attribution'] as String?,
      isDemo: json['isDemo'] as bool,
      timezone: json['timezone'] as String,
      fetchedAt: DateTime.parse(json['fetchedAt'] as String),
      expiresAt: DateTime.parse(json['expiresAt'] as String),
      units: (json['units'] as Map<String, dynamic>).cast<String, String>(),
      observation: json['observation'] == null
          ? null
          : WeatherObservation.fromJson(json['observation'] as Map<String, dynamic>),
      daily: (json['daily'] as List).cast<Map<String, dynamic>>().map(DailyForecast.fromJson).toList(),
      hourly: HourlyForecast.listFromJson(json['hourly']),
    );
  }

  final String providerName;
  final String? attribution;
  final bool isDemo;
  final String timezone;
  final DateTime fetchedAt;
  final DateTime expiresAt;
  final Map<String, String> units;
  final WeatherObservation? observation;
  final List<DailyForecast> daily;

  /// Échéances horaires valides telles que reçues (ordre et passé non filtrés).
  final List<HourlyForecast> hourly;
}

/// Suggestion à examiner : aucune tâche n'est déplacée ni annulée sans validation humaine.
@immutable
class WeatherSuggestion {
  const WeatherSuggestion({
    required this.id,
    required this.activity,
    required this.label,
    required this.explanation,
    required this.startDate,
    required this.endDate,
    required this.relatedTaskIds,
    required this.isExampleThreshold,
  });

  factory WeatherSuggestion.fromJson(Map<String, dynamic> json) {
    final window = json['window'] as Map<String, dynamic>;
    return WeatherSuggestion(
      id: json['id'] as String,
      activity: Activity.fromJson(json['activity'] as String),
      label: json['label'] as String,
      explanation: json['explanation'] as String,
      startDate: window['startDate'] as String,
      endDate: window['endDate'] as String,
      relatedTaskIds: (json['relatedTaskIds'] as List).cast<String>(),
      isExampleThreshold: json['isExampleThreshold'] as bool,
    );
  }

  final String id;
  final Activity activity;
  final String label;
  final String explanation;
  final String startDate;
  final String endDate;
  final List<String> relatedTaskIds;
  final bool isExampleThreshold;
}

@immutable
class WeatherReport {
  const WeatherReport({
    required this.farmId,
    required this.landId,
    required this.availability,
    required this.location,
    required this.locationFromLand,
    required this.message,
    required this.snapshot,
    required this.suggestions,
  });

  factory WeatherReport.fromJson(Map<String, dynamic> json) {
    final location = json['location'] as Map<String, dynamic>?;
    return WeatherReport(
      farmId: json['farmId'] as String,
      landId: json['landId'] as String?,
      availability: WeatherAvailability.fromJson(json['availability'] as String),
      location: location == null ? null : GeoPoint.fromJson(location),
      locationFromLand: location?['source'] == 'land',
      message: json['message'] as String?,
      snapshot: json['snapshot'] == null ? null : WeatherSnapshot.fromJson(json['snapshot'] as Map<String, dynamic>),
      suggestions: (json['suggestions'] as List).cast<Map<String, dynamic>>().map(WeatherSuggestion.fromJson).toList(),
    );
  }

  final String farmId;
  final String? landId;
  final WeatherAvailability availability;
  final GeoPoint? location;
  final bool locationFromLand;
  final String? message;
  final WeatherSnapshot? snapshot;
  final List<WeatherSuggestion> suggestions;

  /// La fraîcheur est réévaluée à l'affichage : une réponse ancienne gardée en
  /// mémoire devient périmée sans nouvel appel.
  bool isStaleAt(DateTime now) => snapshot != null && !snapshot!.expiresAt.isAfter(now);

  WeatherDisplayState stateAt(DateTime now) => switch (availability) {
    WeatherAvailability.noCoordinates => WeatherDisplayState.absent,
    WeatherAvailability.providerNotConfigured => WeatherDisplayState.unconfigured,
    WeatherAvailability.available when isStaleAt(now) => WeatherDisplayState.stale,
    WeatherAvailability.available when snapshot!.isDemo => WeatherDisplayState.demo,
    WeatherAvailability.available => WeatherDisplayState.fresh,
    _ => WeatherDisplayState.error,
  };

  /// Jusqu'à [limit] prochaines échéances horaires, par ordre chronologique. Vide si la copie est périmée,
  /// absente ou en erreur (jamais de prévision périmée présentée comme actuelle). Une échéance à l'instant
  /// exact est conservée (même règle que les règles d'alerte) ; les échéances passées et doublons sont écartés.
  List<HourlyForecast> upcomingHourlyAt(DateTime now, {int limit = maxUpcomingHourly}) {
    final state = stateAt(now);
    final source = snapshot;
    if (source == null || (state != WeatherDisplayState.fresh && state != WeatherDisplayState.demo)) return const [];
    final seen = <int>{};
    final upcoming = [
      for (final slot in source.hourly)
        if (!slot.validAt.isBefore(now) && seen.add(slot.validAt.millisecondsSinceEpoch)) slot,
    ]..sort((a, b) => a.validAt.compareTo(b.validAt));
    return upcoming.take(limit).toList(growable: false);
  }

  /// Suggestions affichables : jamais issues d'une copie périmée.
  List<WeatherSuggestion> suggestionsAt(DateTime now) => isStaleAt(now) ? const [] : suggestions;
}
