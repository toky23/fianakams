# Fianakams

Application Flutter (Android, iOS, web) de gestion d’une entreprise agricole familiale multi-fermes à Madagascar, avec backend TypeScript modulaire, contrat OpenAPI et infrastructure AWS CDK.

## Documents de référence

- [Cahier des charges fonctionnel](docs/CAHIER_DES_CHARGES.md)
- [Spécifications techniques](docs/SPECIFICATIONS_TECHNIQUES.md)
- [Plan de réalisation et prompt pour Cursor](docs/PLAN_IMPLEMENTATION_CURSOR.md)
- [Mentions tierces](THIRD_PARTY_NOTICES.md)

## État du projet (étape 0 — socle)

Le socle fonctionne entièrement en **mode local avec des données fictives**. Rien n’est déployé sur AWS, rien n’est publié.

Ce qui existe :

- **Entreprise > fermes > terrains > parcelles** : trois fermes de démonstration (Côte Est, Hautes Terres, Sud-Ouest) avec activités, terrains de plusieurs hectares, parcelles, lots d’animaux et affectations d’employés distinctes. Sélecteur de ferme dans l’en-tête ; « Toutes les fermes » n’est proposé qu’avec le droit de consolidation.
- **Droits locaux par ferme** : rôles responsable / employé, accès financier par ferme ; les données d’une ferme non affectée renvoient 404. Cinq profils de démonstration sont sélectionnables dans Paramètres.
- **Finances par ferme** : comptes de ferme et comptes partagés (droit `finance.organization`), vue consolidée sans double comptage. Montants en unités mineures, décimales exactes.
- **Météo extérieure par coordonnées** (ferme ou terrain) : source, heure de mise à jour, âge, expiration et états démonstration / à jour / périmée / coordonnées absentes / fournisseur non configuré / erreur. Les conditions intérieures du poulailler ne sont jamais déduites de la météo extérieure.
- **Règles météo configurables** (cultures et poules pondeuses) produisant des suggestions dédupliquées « à examiner » ; aucune replanification sans validation humaine (boutons désactivés dans le socle).
- **Acquisitions foncières** : dossiers de suivi par terrain avec étapes configurables (visite, vérification, accord et paiements vendeur, notaire, géomètre, bornage, enregistrement, titre), blocages, relances, responsables et pièces protégées. Trois axes séparés : démarches administratives, paiement du vendeur, disponibilité du terrain. Synthèse financière calculée depuis les documents et règlements (prix convenu versionné, acomptes, frais, budget, reste vendeur, coût total, avances familiales remboursées comptées une seule fois). Dossiers sans ferme de destination possibles. Ce suivi reprend le processus familial et **ne certifie aucune procédure légale** ; aucun titre réel, aucune pièce d’identité réelle, aucun paiement ni démarche externe n’est exécuté.
- **Interface** : style vert forêt inspiré d’Ademin/FlutKit, réécrit à partir des motifs du modèle MIT « Flutter Responsive Admin Dashboard » ; menu latéral sur ordinateur et tablette, barre de navigation + « Plus » sur téléphone ; états de chargement, vide, erreur et panne réseau simulée.

## Prérequis

| Outil   | Version                                                                    |
| ------- | -------------------------------------------------------------------------- |
| Flutter | 3.41.9 (Dart 3.11.5), `/opt/homebrew/bin/flutter`                          |
| Node.js | 22 (voir `.nvmrc`, `>=22.13 <23`)                                          |
| Android | JDK 17 (`temurin-17`) ; le JDK 25 configuré dans Flutter est refusé par Gradle |
| iOS     | Xcode 27, cible iOS 15.0                                                   |
| AWS     | profil **`default`** de ce Mac (région `eu-west-3`), jamais `tokyintomada` |

Les dépendances sont figées : `package-lock.json` (npm) et `pubspec.lock` (Flutter, `flutter pub get --enforce-lockfile`).

## Commandes

### Backend, contrat, infrastructure

```sh
npm ci
npm run check            # format, lint, types, fixtures, contrat OpenAPI, tests, synthèse CDK
npm run dev --workspace backend   # API locale sur http://localhost:3000, données fictives
npm run synth            # cdk synth --profile default (aucun déploiement)
npm run aws:whoami --workspace infra
```

`fixtures/demo.json` est la source unique des données de démonstration. Après modification :

```sh
node scripts/sync-fixtures.mjs   # copie vers apps/fianakams/assets/fixtures/demo.json
npm run fixtures:check
```

### Application Flutter

```sh
cd apps/fianakams
flutter pub get --enforce-lockfile
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test

# Web (le port 5000 est pris par AirPlay sur macOS)
flutter run -d chrome --web-port 8085 --dart-define=FIANAKAMS_MODE=local
flutter build web --release --dart-define=FIANAKAMS_MODE=local

# Android (passer par Gradle avec le JDK 17)
cd android && JAVA_HOME=/Library/Java/JavaVirtualMachines/temurin-17.jdk/Contents/Home ./gradlew assembleDebug

# iOS
flutter build ios --simulator --debug --dart-define=FIANAKAMS_MODE=local
flutter build ios --release --no-codesign --dart-define=FIANAKAMS_MODE=local
```

Modes (`--dart-define=FIANAKAMS_MODE=…`) :

- `local` : données fictives embarquées, aucun appel réseau (`LocalBackend`, portage Dart des routes de lecture du backend) ;
- `localApi` : serveur de développement (`npm run dev`), URL par défaut `http://localhost:3000`, modifiable par `FIANAKAMS_API_BASE_URL` ;
- `remote` : backend AWS réel — affiche « Connexion pas encore disponible » tant que Cognito n’est pas intégré.

Un build release sans `FIANAKAMS_MODE` explicite est refusé.

## Intégration continue

`.github/workflows/ci.yml` exécute les contrôles npm, la synthèse CDK (sans compte AWS), puis format, analyse, tests et build web Flutter.

## Limites réelles

- **Aucun service AWS déployé** ; Cognito, DynamoDB et le stockage des pièces ne sont pas raccordés. Le mode `remote` est un écran d’attente.
- **Écriture non implémentée** : le socle ne fait que lire. La gestion réelle des acquisitions et des finances (saisie, règlements, validations) sera raccordée après les droits multi-fermes et le moteur financier.
- **Comptes de trésorerie** : lus uniquement en mode local, pas encore exposés par l’API.
- **Météo** : aucun fournisseur réel choisi ; seules les prévisions de démonstration et les états d’erreur simulés existent. Les suggestions ne déclenchent aucune replanification.
- **Parité `LocalBackend` / backend** : assurée par des tests miroirs sur la même fixture, pas par une comparaison automatique.
- **iOS** : avec Xcode 27, `lipo -verify_arch` n’accepte plus plusieurs architectures et casse le build simulateur de Flutter 3.41.9. Contournement dans `ios/Flutter/{Debug,Release}.xcconfig` : `x86_64` exclu pour le simulateur (simulateur arm64 uniquement). Aucune signature ni test sur appareil réel.
- **Android** : `flutter build apk` utilise le JDK 25 et échoue ; utiliser `./gradlew` avec le JDK 17.
- **`npm audit`** signale un avertissement transitif (`minimatch`) dans les outils de développement, sans impact sur le code exécuté.
- **Caméras, stocks avancés et appels IA réels** : non implémentés (écrans « bientôt »).
- **Style** : aucun code, image ni ressource propriétaire d’Ademin ou FlutKit n’est utilisé ; seule une direction visuelle a été reprise, sans licence achetée.
