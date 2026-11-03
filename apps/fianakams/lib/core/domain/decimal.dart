/// Décimaux exacts (surfaces, quantités) en entiers mis à l'échelle, comme le
/// backend (`backend/src/shared/decimal.ts`) : aucune addition de flottants.
abstract final class ExactDecimal {
  static const scale = 4;
  static final _factor = BigInt.from(10).pow(scale);
  static final _pattern = RegExp(r'^(-)?(\d+)(?:\.(\d+))?$');

  static BigInt parse(String value) {
    final match = _pattern.firstMatch(value);
    if (match == null) throw FormatException('Décimal invalide : $value');
    final fraction = match.group(3) ?? '';
    if (fraction.length > scale) throw FormatException('Plus de $scale décimales : $value');
    final scaled = BigInt.parse(match.group(2)!) * _factor + BigInt.parse(fraction.padRight(scale, '0'));
    return match.group(1) != null ? -scaled : scaled;
  }

  /// Forme canonique sans zéros superflus (`12.5`, `3`, `0.0625`).
  static String format(BigInt scaled) {
    final negative = scaled.isNegative;
    final abs = scaled.abs();
    final integer = abs ~/ _factor;
    final fraction = (abs % _factor).toString().padLeft(scale, '0').replaceFirst(RegExp(r'0+$'), '');
    return '${negative ? '-' : ''}$integer${fraction.isEmpty ? '' : '.$fraction'}';
  }

  static BigInt sum(Iterable<String> values) => values.fold(BigInt.zero, (total, v) => total + parse(v));

  static String sumFormatted(Iterable<String> values) => format(sum(values));

  /// Affichage français (`12,5`), la valeur restant exacte.
  static String display(String value) => value.replaceFirst('.', ',');
}
