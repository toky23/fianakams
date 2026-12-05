import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

/// Décalages des fuseaux utilisés par les exploitations. Madagascar n'applique
/// pas d'heure d'été : un décalage fixe suffit sans base de fuseaux embarquée.
const _fixedOffsets = <String, Duration>{'Indian/Antananarivo': Duration(hours: 3), 'UTC': Duration.zero};

class TimeZoneInfo {
  const TimeZoneInfo(this.id, this.offset, this.label);
  final String id;
  final Duration offset;
  final String label;
}

TimeZoneInfo timeZoneInfo(String timezone) {
  final offset = _fixedOffsets[timezone];
  if (offset == null) throw ArgumentError('Fuseau non pris en charge : $timezone');
  final hours = offset.inHours;
  final label = timezone == 'Indian/Antananarivo'
      ? 'heure de Madagascar, UTC+3'
      : 'UTC${hours == 0 ? '' : (hours > 0 ? '+$hours' : '$hours')}';
  return TimeZoneInfo(timezone, offset, label);
}

/// Date métier `YYYY-MM-DD` d'un instant dans le fuseau donné.
String localDateIn(String timezone, DateTime instant) {
  final local = instant.toUtc().add(timeZoneInfo(timezone).offset);
  return '${local.year.toString().padLeft(4, '0')}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

/// Heure murale `HH:mm` d'un instant dans le fuseau donné.
String localTimeIn(String timezone, DateTime instant) {
  final local = instant.toUtc().add(timeZoneInfo(timezone).offset);
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

String addDaysToLocalDate(String date, int days) {
  final parsed = DateTime.parse('${date}T00:00:00Z').add(Duration(days: days));
  return localDateIn('UTC', parsed);
}

/// Horodatage affiché dans le fuseau de la ferme, fuseau explicitement indiqué.
String formatInstantIn(String timezone, DateTime instant, {bool withZone = true}) {
  final info = timeZoneInfo(timezone);
  final wall = instant.toUtc().add(info.offset);
  final text = DateFormat.yMMMd(
    'fr',
  ).add_Hm().format(DateTime.utc(wall.year, wall.month, wall.day, wall.hour, wall.minute));
  return withZone ? '$text (${info.label})' : text;
}

/// Ancienneté lisible (« il y a 20 min », « il y a 30 h »).
String formatAge(Duration age) {
  if (age.isNegative) return 'dans le futur';
  if (age.inMinutes < 1) return 'à l’instant';
  if (age.inMinutes < 120) return 'il y a ${age.inMinutes} min';
  if (age.inHours < 72) return 'il y a ${age.inHours} h';
  return 'il y a ${age.inDays} j';
}

/// Horloge injectable : les tests figent l'instant, l'application lit l'heure système.
final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);
