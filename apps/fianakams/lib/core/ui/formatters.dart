import 'package:intl/intl.dart';

const appLocale = 'fr';

/// Formate une date métier `YYYY-MM-DD` telle quelle, sans conversion de fuseau.
String formatLocalDate(String isoDate) {
  final parts = isoDate.split('-').map(int.tryParse).toList();
  if (parts.length != 3 || parts.any((p) => p == null)) return isoDate;
  final date = DateTime.utc(parts[0]!, parts[1]!, parts[2]!);
  return DateFormat.yMMMd(appLocale).format(date);
}

/// Montant en unités mineures entières, formaté sans passer par un flottant.
String formatMoney(int minor, {required String currencyCode, required int decimals}) {
  final negative = minor < 0;
  final abs = minor.abs();
  final factor = BigInt.from(10).pow(decimals).toInt();
  final major = NumberFormat.decimalPattern(appLocale).format(abs ~/ factor);
  final fraction = decimals == 0 ? '' : ',${(abs % factor).toString().padLeft(decimals, '0')}';
  return '${negative ? '-' : ''}$major$fraction $currencyCode';
}

/// Formate un horodatage en UTC, explicitement indiqué. La conversion vers le
/// fuseau de l'exploitation nécessitera une base de fuseaux (étape 1).
String formatTimestampUtc(DateTime timestamp) {
  return '${DateFormat.yMMMd(appLocale).add_Hm().format(timestamp.toUtc())} UTC';
}
