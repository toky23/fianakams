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

  group('connexion Cognito', () {
    AppConfig cognito(String mode, {String host = '', String clientId = ''}) => AppConfig.resolve(
      rawMode: mode,
      rawApiBaseUrl: mode == 'local' ? '' : 'https://api.exemple.invalid',
      rawCognitoHost: host,
      rawCognitoClientId: clientId,
      isRelease: true,
    );

    test('sans valeurs, le mode connecté reste valide mais fermé', () {
      final config = cognito('remote');
      expect(config.isValid, isTrue);
      expect(config.hasCognito, isFalse);
    });

    test('hôte et client sont retenus en mode connecté, schéma et barres retirés', () {
      final config = cognito('remote', host: ' https://Connexion.Exemple.invalid/ ', clientId: ' clientfictif123 ');
      expect(config.isValid, isTrue);
      expect(config.hasCognito, isTrue);
      expect(config.cognitoHost, 'connexion.exemple.invalid');
      expect(config.cognitoClientId, 'clientfictif123');
    });

    test('hôte et client doivent être fournis ensemble', () {
      expect(cognito('remote', host: 'connexion.exemple.invalid').configurationError, contains('ensemble'));
      expect(cognito('remote', clientId: 'clientfictif123').configurationError, contains('ensemble'));
    });

    test('un hôte ou un client malformé est refusé', () {
      for (final host in [
        'connexion',
        'connexion.exemple.invalid:8443',
        'connexion.exemple.invalid?x=1',
        'a b.invalid',
      ]) {
        expect(
          cognito('remote', host: host, clientId: 'clientfictif123').isValid,
          isFalse,
          reason: host,
        );
      }
      expect(cognito('remote', host: 'connexion.exemple.invalid', clientId: 'client&secret=1').isValid, isFalse);
    });

    test('les modes de démonstration ignorent toute valeur Cognito', () {
      for (final mode in ['local', 'local-api']) {
        final config = cognito(mode, host: 'connexion.exemple.invalid', clientId: 'clientfictif123');
        expect(config.isValid, isTrue, reason: mode);
        expect(config.hasCognito, isFalse, reason: mode);
        expect(config.cognitoHost, isEmpty, reason: mode);
        expect(config.cognitoClientId, isEmpty, reason: mode);
      }
    });
  });
}
