import 'package:fianakams/core/domain/decimal.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/ui/formatters.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  test('les surfaces s’additionnent exactement, sans flottant', () {
    expect(ExactDecimal.sumFormatted(['0.1', '0.2']), '0.3');
    expect(ExactDecimal.sumFormatted(['4.25', '6']), '10.25');
    expect(ExactDecimal.format(ExactDecimal.parse('12.5') - ExactDecimal.sum(['4.25', '6'])), '2.25');
    expect(ExactDecimal.format(ExactDecimal.parse('-0.0625')), '-0.0625');
    expect(ExactDecimal.display('8.75'), '8,75');
  });

  test('refuse les décimaux invalides ou trop précis', () {
    expect(() => ExactDecimal.parse('1,5'), throwsFormatException);
    expect(() => ExactDecimal.parse('0.00001'), throwsFormatException);
  });

  test('la date métier suit le fuseau de Madagascar (UTC+3, sans heure d’été)', () async {
    await initializeDateFormatting('fr');
    expect(localDateIn('Indian/Antananarivo', DateTime.utc(2026, 11, 2, 21, 30)), '2026-11-03');
    expect(localDateIn('Indian/Antananarivo', DateTime.utc(2026, 7, 2, 20, 59)), '2026-07-02');
    expect(formatInstantIn('Indian/Antananarivo', DateTime.utc(2026, 11, 2, 9)), contains('12:00'));
    expect(formatInstantIn('Indian/Antananarivo', DateTime.utc(2026, 11, 2, 9)), contains('UTC+3'));
    expect(() => localDateIn('Europe/Paris', DateTime.utc(2026)), throwsArgumentError);
  });

  test('les montants mineurs se formatent sans perte', () async {
    await initializeDateFormatting('fr');
    final text = formatMoney(1000000, currencyCode: 'XTS', decimals: 2);
    expect(text.replaceAll(RegExp(r'\s'), ' '), '10 000,00 XTS');
    expect(formatMoney(-5, currencyCode: 'XTS', decimals: 2), '-0,05 XTS');
  });
}
