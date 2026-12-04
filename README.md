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
- `remote` : API dédiée réelle. Sur le web, avec `FIANAKAMS_COGNITO_HOST` et `FIANAKAMS_COGNITO_CLIENT_ID`, la connexion hébergée Cognito est ouverte (voir ci-dessous). Sans ces deux valeurs, ou sur Android et iOS, l’écran « Connexion pas encore disponible » reste affiché.

Un build release sans `FIANAKAMS_MODE` explicite est refusé.

### Mode connecté (web)

Commande de build. Les valeurs entre chevrons sont à fournir au moment du build ; aucune n’est versionnée :

```sh
cd apps/fianakams
flutter build web --release \
  --dart-define=FIANAKAMS_MODE=remote \
  --dart-define=FIANAKAMS_API_BASE_URL=https://<domaine-de-l-api-dediee> \
  --dart-define=FIANAKAMS_COGNITO_HOST=<domaine-de-connexion-cognito> \
  --dart-define=FIANAKAMS_COGNITO_CLIENT_ID=<identifiant-du-client-public>
```

| dart-define                   | Contenu                                                                           |
| ----------------------------- | --------------------------------------------------------------------------------- |
| `FIANAKAMS_MODE`              | `remote`                                                                          |
| `FIANAKAMS_API_BASE_URL`      | URL `https://` complète de l’API dédiée                                           |
| `FIANAKAMS_COGNITO_HOST`      | domaine de la connexion hébergée, sans chemin (`https://` et `/` final retirés)   |
| `FIANAKAMS_COGNITO_CLIENT_ID` | client **public** sans secret ; aucun secret n’est attendu ni accepté par le code |

Les deux valeurs Cognito vont ensemble : une seule fournie rend la configuration invalide. Elles sont ignorées dans les modes `local` et `local-api`, qui n’ouvrent jamais de session.

Fonctionnement :

- « Se connecter » redirige vers `/oauth2/authorize` en Authorization Code avec PKCE `S256` (`scope` : `openid email profile`). Le vérificateur et le `state` de la tentative sont gardés dans le `sessionStorage` de l’onglet, puis consommés au retour, même en cas d’échec : un retour rejoué, sans tentative ou avec un `state` différent est rejeté sans échange de code. Un refus de Cognito affiche un message fixe, sans reprendre `error_description`.
- Retour sur `<origine>/auth/callback`, déconnexion vers `/logout` avec `logout_uri=<origine>/`. Ces adresses doivent déjà figurer dans les listes autorisées du client Cognito (c’est le cas pour le site publié) ; ce build n’en ajoute aucune.
- Le jeton d’accès reste en mémoire et n’est envoyé (`Authorization: Bearer`) qu’à l’origine de `FIANAKAMS_API_BASE_URL`. Seul le jeton de renouvellement est conservé, dans le `sessionStorage` de l’onglet ; il est oublié à la déconnexion ou si Cognito le refuse. L’en-tête de démonstration `X-Fianakams-Local-User` n’est jamais envoyé en mode connecté.
- Aucune inscription libre : l’écran renvoie au courriel d’invitation.
- Les adresses n’ont plus de `#` (`/auth/callback`, `/finances`…). L’hébergement doit renvoyer `index.html` pour tout chemin inconnu (mode application monopage), comme le fait déjà le site publié. Si une politique de sécurité de contenu est appliquée, `connect-src` doit autoriser le domaine Cognito (échange de jeton depuis le navigateur) et celui de l’API.

### Écarts avec le site publié (à lire avant tout déploiement de `main`)

Le build de `main` ouvre la connexion, appelle l’API dédiée avec la session et se déconnecte, mais **il ne peut pas remplacer le site publié tel quel** : la source publiée contient des fonctions métier absentes de `main`. Les déployer à la place ferait perdre le parcours actuel.

Incompatibilités de lecture, relevées dans la source publiée et non vérifiées contre l’API réelle (aucun compte utilisé) :

- **Rôles de ferme** : la version publiée lit `admin`, `manager` et `employee` (anciennes valeurs `worker` et `viewer` converties côté serveur). `main` ne connaît que `manager`, `worker` et `viewer` et rejette `admin` et `employee` : la liste des fermes, et donc la plupart des écrans, échoueraient.
- **Activités et types de site** : la version publiée accepte `construction`, `lodging`, `rental`, `event`, `catering`, `leisure` et un `siteType` ; `main` rejette toute activité autre que `crops`, `poultry` et `pigs`.
- **Tâches sans activité** : acceptées par la version publiée, refusées par `main`.

Fonctions présentes sur le site, absentes de `main` :

- **Immobilier & accueil** (`/immobilier`) : chantiers et événements de site, profil « Cuisinière maison d’hôtes ».
- **Tâches** : planning, création (récurrence, modèles de tâches), détail, réassignation, replanification, démarrage, compte rendu, validation, correction, annulation ; tâches d’alimentation et leurs modèles ; signalement des soucis.
- **Exploitation** : détail et historique des parcelles et des lots, traçabilité, fiches animal et plantation.
- **Sites / fermes** : équipe du site, stocks, personnel, carte des terrains et actions sur les terrains.
- **Finances** : paie (globale et par travailleur), synthèse financière, documents financiers et leurs étapes.
- **Acquisitions foncières** : création et modification de dossiers (permission `acquisition.manage`) ; filtre « Mes dossiers » en mode connecté (le site lit l’identifiant du compte dans `/v1/me/organizations`, champ absent du contrat de `main`).
- **Entreprise** (Paramètres) : membres, invitations, journal d’audit, création d’entreprise, réglages, activation des membres, choix entre plusieurs entreprises.
- **Notifications** : marquage comme lue. **Assistant** : réponses locales.
- **Écritures** : commandes idempotentes (`Idempotency-Key`, `If-Match`) et file de synchronisation hors ligne ; `main` ne fait que lire.

## Intégration continue

`.github/workflows/ci.yml` exécute les contrôles npm, la synthèse CDK (sans compte AWS), puis format, analyse, tests et build web Flutter.

## Limites réelles

- **Aucun service AWS déployé depuis ce dépôt** ; DynamoDB et le stockage des pièces ne sont pas raccordés. La connexion Cognito du mode `remote` n’existe que sur le web et n’a été éprouvée qu’avec des doublures (aucun compte réel) ; le jeton de renouvellement n’est pas révoqué à la déconnexion (seule la session hébergée est fermée) et la page d’origine d’un lien profond n’est pas conservée après connexion.
- **Écriture non implémentée** : le socle ne fait que lire. La gestion réelle des acquisitions et des finances (saisie, règlements, validations) sera raccordée après les droits multi-fermes et le moteur financier.
- **Comptes de trésorerie** : lus uniquement en mode local, pas encore exposés par l’API.
- **Météo** : aucun fournisseur réel choisi ; seules les prévisions de démonstration et les états d’erreur simulés existent. Les suggestions ne déclenchent aucune replanification.
- **Parité `LocalBackend` / backend** : assurée par des tests miroirs sur la même fixture, pas par une comparaison automatique.
- **iOS** : avec Xcode 27, `lipo -verify_arch` n’accepte plus plusieurs architectures et casse le build simulateur de Flutter 3.41.9. Contournement dans `ios/Flutter/{Debug,Release}.xcconfig` : `x86_64` exclu pour le simulateur (simulateur arm64 uniquement). Aucune signature ni test sur appareil réel.
- **Android** : `flutter build apk` utilise le JDK 25 et échoue ; utiliser `./gradlew` avec le JDK 17.
- **`npm audit`** signale un avertissement transitif (`minimatch`) dans les outils de développement, sans impact sur le code exécuté.
- **Caméras, stocks avancés et appels IA réels** : non implémentés (écrans « bientôt »).
- **Style** : aucun code, image ni ressource propriétaire d’Ademin ou FlutKit n’est utilisé ; seule une direction visuelle a été reprise, sans licence achetée.
