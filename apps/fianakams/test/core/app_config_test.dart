import 'package:fianakams/core/config/app_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  AppConfig resolve(String mode, {String url = '', bool release = false}) =>
      AppConfig.resolve(rawMode: mode, rawApiBaseUrl: url, isRelease: release);

  test('le mode local est le défaut en développement uniquement', () {
    expect(resolve('').mode, AppMode.local);
    expect(resolve('').isValid, isTrue);
    expect(resolve('', release: true).isValid, isFalse);
    expect(resolve('local', release: true).isValid, isTrue);
  });

  test('les deux modes locaux signalent des données fictives', () {
    expect(resolve('local').mode.usesFictitiousData, isTrue);
    expect(resolve('local-api').mode.usesFictitiousData, isTrue);
    expect(resolve('remote', url: 'https://api.exemple.invalid').mode.usesFictitiousData, isFalse);
  });

  test('l’API locale utilise localhost:3000 par défaut', () {
    final config = resolve('local-api');
    expect(config.isValid, isTrue);
    expect(config.apiBaseUrl.toString(), 'http://localhost:3000');
    expect(resolve('local-api', url: 'http://10.0.2.2:3000').apiBaseUrl?.host, '10.0.2.2');
  });

  test('le mode connecté exige une URL https', () {
    expect(resolve('remote').isValid, isFalse);
    expect(resolve('remote', url: 'http://api.exemple.invalid').isValid, isFalse);
    expect(resolve('remote', url: 'pas une url').isValid, isFalse);
    expect(resolve('remote', url: 'https://api.exemple.invalid').isValid, isTrue);
  });

  test('un mode inconnu est refusé avec un message en français', () {
    final config = resolve('prod');
    expect(config.isValid, isFalse);
    expect(config.configurationError, contains('inconnu'));
  });
}
