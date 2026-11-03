# Fianakams — Spécifications techniques pour Cursor

Version 1.0 — 2 novembre 2026. Référence fonctionnelle : [cahier des charges](CAHIER_DES_CHARGES.md).

## 1. Statut et principes

Le dépôt était vide lors du cadrage. Ce document décrit une architecture proposée, pas une application déjà implémentée. Flutter et AWS sont des choix confirmés par le porteur du projet ; les bibliothèques et services ci-dessous constituent des décisions initiales à éprouver lors du socle technique.

Conserver un monolithe modulaire, une API métier et un seul système de référence. Réaliser les fonctionnalités par tranches utilisables. Ne pas créer de microservices, de moteur comptable légal, de prédiction agricole ou de pipeline vidéo dans le socle.

## 2. Architecture retenue

- Client : Flutter stable et Dart, un projet Android/iOS/web ; navigation avec go_router, état avec Riverpod, requêtes avec Dio, modèles immuables et sérialisation générée si utile.
- Cache et file locale : Drift/SQLite sur mobile et sa configuration web compatible navigateur. Valider le stockage web, les workers et les en-têtes requis dans le prototype ; ne pas supposer qu’un adaptateur mobile fonctionne sur web.
- Identité : Amazon Cognito User Pool ; client public sans secret, connexion via flux pris en charge par le SDK Flutter. Pour une connexion hébergée, utiliser Authorization Code avec PKCE. Valider le renouvellement de session sur chaque plateforme.
- API : Amazon API Gateway HTTP API, autorisation JWT Cognito ; fonctions AWS Lambda TypeScript avec validation d’entrée (Zod ou équivalent).
- Données : Amazon DynamoDB, tables définies par domaine et index explicites, transactions pour les opérations atomiques. Aucun accès direct du client aux tables.
- Pièces jointes : Amazon S3 privé, envoi et consultation par URL signée courte délivrée après contrôle métier.
- IA : Amazon Bedrock appelé par le serveur ; modèle et région configurables, sélectionnés après vérification de leur disponibilité, du français, du coût et des règles de traitement des données.
- Planification : EventBridge Scheduler déclenchant la génération idempotente des tâches et rappels.
- Infrastructure : AWS CDK TypeScript ; environnements dev, staging et prod isolés. Pas de double définition via Amplify Gen 2 et CDK.
- Hébergement web : build Flutter statique sur S3 privé derrière CloudFront avec accès d’origine contrôlé, HTTPS et réécriture des routes SPA ; exclure les routes d’API de ce fallback.
- Exploitation : CloudWatch pour métriques, journaux structurés et alertes ; Secrets Manager seulement pour les secrets serveur réellement nécessaires.

Amplify Flutter peut être utilisé uniquement comme adaptateur Cognito si retenu au prototype. Son adoption ne fournit pas automatiquement le protocole hors connexion décrit ici.

## 3. Organisation du dépôt cible

```text
apps/fianakams/                 # projet Flutter
  lib/app/                     # démarrage, thème, routes
  lib/core/                    # API, identité, erreurs, stockage, synchronisation
  lib/features/
    organization/
    finance/
    crops/
    livestock/
    tasks/
    assistant/
    notifications/
  test/
  integration_test/
backend/
  src/modules/                 # mêmes domaines métiers
  src/shared/                  # autorisation, erreurs, DynamoDB, audit
  test/
infra/                         # CDK TypeScript
contracts/openapi.yaml         # contrat REST versionné
fixtures/                      # données fictives déterministes
scripts/                       # développement et contrôles
docs/                          # documentation
```

Dans chaque fonctionnalité Flutter, séparer présentation, logique métier et accès aux données lorsque ces couches ont une responsabilité réelle. Le code métier ne dépend ni des widgets ni du SDK AWS.

Verrouiller les versions des dépendances après vérification de compatibilité ; commettre les lockfiles applicatifs. Ne pas choisir de numéros de version à partir de ce document.

## 4. Modèle commun et conventions

Identifiants UUID générés côté client pour les créations synchronisables. Toutes les entités portent `id`, `organizationId`, `createdAt`, `updatedAt`, `createdBy`, `version`. Dates techniques ISO 8601 UTC ; date métier `YYYY-MM-DD` interprétée dans le fuseau de l’entreprise. Ne jamais déduire une période métier du fuseau du téléphone.

Montants entiers en sous-unités de la devise, avec nombre de décimales configuré suivant la devise ; pas de flottants. Vérifier la plage entière sûre côté TypeScript. Quantités en chaînes décimales validées avec unité explicite ; opérations décimales exactes côté serveur. Aucun mélange d’unités sans conversion déclarée.

Toute relation doit pointer vers une entité de la même entreprise. Les validations et plafonds s’appliquent aussi en accès concurrent. Les opérations publiées sont immuables ; les fiches opérationnelles peuvent être archivées.

## 5. Entités et invariants

### Organisation et identité

`Organization` : nom, devise, décimales, fuseau, paramètres de clôture.
`Membership` : organizationId, cognitoSub, rôles, état, périmètres et permissions complémentaires.
`Invitation` : destinataire, rôles, expiration, jeton stocké sous forme de condensat, état.

Le JWT prouve l’identité ; les droits et l’appartenance courante sont relus côté serveur. Ne pas faire confiance à un organizationId envoyé dans le corps. La création d’entreprise et de sa première membership admin est atomique et contrôlée. Une invitation n’est utilisable qu’une fois et par l’identité destinataire vérifiée.

### Finance

- `CashAccount` : nom, type, devise héritée, état.
- `FamilyFunding` : membre, nature capital/prêt/avance, montant et mode (versement à l’entreprise ou dépense personnelle), références liées.
- `BusinessDocument` : vente/charge/équipement, date métier, total, tiers, catégorie, état, ventilation et références.
- `Settlement` : document, compte ou payeur familial, montant, date, état ; solde restant contrôlé.
- `FinancialPosting` : écriture interne immuable représentant les effets signés sur trésorerie, ventes, charges, dettes/créances ou relations familiales ; référence source et éventuelle écriture annulée.
- `Distribution` : membre, montant, date, compte, approbateur, motif et enveloppe familiale de référence.
- `PeriodLock` : date de clôture et auteur ; une correction d’une période close est enregistrée dans une période ouverte et référence l’origine.

Une charge payée personnellement crée une charge et un solde dû au membre sans mouvement de caisse de l’entreprise ; son remboursement réduit ce solde et la caisse, sans nouvelle charge. Une avance versée en caisse ne crée pas de charge. Un transfert génère deux mouvements de caisse liés dans une transaction. Une contre-opération inverse les effets d’origine et ne peut dépasser ce qui reste annulable.

Conserver un journal de gestion interne ; ne pas le présenter comme un grand livre légal. Les écritures détaillées, les soldes de contrôle et l’audit sont écrits dans la même transaction. Un échec ne doit laisser aucun effet partiel. Limiter les ventilations d’un document à 20 en V1 pour borner la taille des transactions ; au-delà, retourner une erreur explicite.

### Exploitation

`Activity` : référence un cycle, lot ou frais généraux ; sert de rattachement financier commun.
`Plot` : nom, surface et unité, position facultative, état, activeCycleId.
`CropCycle` : parcelle, espèce, variété, dates, état, activityId.
`CropIntervention` et `Harvest` : cycle, date, type, quantités, notes.
`AnimalBatch` : espèce poule/porc, bâtiment, effectif courant, activityId.
`AnimalMovement` : lot, motif, delta entier, date, référence de vente/transfert.
`FeedRecord`, `HealthRecord`, `EggCollection`, `WeightRecord` : lot, date, quantité/unité ou observation, auteur et justificatifs.

Ouvrir un cycle met à jour conditionnellement le pointeur de la parcelle : il doit être vide. Les mouvements d’animaux vérifient la version et l’effectif en transaction. Un transfert met à jour les deux lots atomiquement. Une vente d’animaux lie document et mouvement sans double application, y compris après reprise réseau.

### Travail et supports

`TaskSeries` : fréquence, intervalle, jours, heure locale, fuseau, début/fin, version de règle.
`TaskOccurrence` : série facultative, date locale, assigné, activité, état, échéance UTC, version.
`TaskReport` : tâche, commentaire, quantités, photos, état de validation.
`Attachment` : propriétaire métier, clé S3, taille, MIME, état pending/ready/rejected.
`Notification` : destinataire, événement, lu/non lu, référence.
`AuditEvent` : acteur, entreprise, action, objet, champs modifiés ou références de journal, date, requestId.

## 6. Persistance et accès DynamoDB

Tables proposées : Organizations, Memberships, Invitations, Finance, Activities, Plots, Crops, Livestock, Tasks, Attachments, Notifications, Audit, Idempotency. Définir clés et index dans le contrat de stockage avant les handlers ; limiter les tables supplémentaires aux besoins mesurés.

Pour les tables métier : partition principale `ORG#{organizationId}`, clé de tri `{TYPE}#{id}`. Les index de liste incluent entreprise, type et période/activité/utilisateur selon la requête. Pour les écritures financières et l’audit, partitionner aussi par mois afin de borner les lectures ; conserver des pointeurs par id pour le détail. Memberships permet une recherche par entreprise et identité sans scan global.

Accès obligatoires : mes entreprises ; mes tâches ouvertes par échéance ; cycles d’une parcelle ; événements d’un lot par date ; documents par période/état ; écritures par période/activité/membre ; éléments d’audit par période et objet.

Lister avec un curseur opaque et un ordre stable ; pas de `Scan` sur les parcours courants. Les index secondaires étant éventuellement cohérents, les réponses de mutation retournent l’état confirmé ; les contrôles financiers utilisent des lectures fortes sur les clés principales et des conditions transactionnelles.

Les indicateurs sont calculés à partir des écritures validées. Pour le volume initial, lire les partitions ciblées avec pagination complète côté serveur et une plage bornée ; ne jamais calculer sur la seule première page. Si un résultat nécessite un traitement long, produire un export asynchrone ou une projection reconstruisible avec watermark. Une projection doit exposer sa fraîcheur et ne sert jamais à autoriser un remboursement concurrent.

## 7. Contrat API

Préfixe `/v1/organizations/{organizationId}` sauf identité et création d’entreprise. OpenAPI constitue la référence des champs et réponses avant implémentation.

Endpoints principaux :

- `POST /v1/organizations`, `GET /v1/me/organizations`.
- `GET/PATCH /settings`, `POST /invitations`, `GET/PATCH /members/{id}`.
- `GET/POST /cash-accounts`, `/fundings`, `/documents`, `/distributions`.
- `POST /documents/{id}/submit`, `/approve`, `/reject`, `/reverse`.
- `POST /documents/{id}/settlements`, `POST /fundings/{id}/repayments`, `POST /transfers`.
- `GET /finance/summary?from=&to=&activityId=`, `POST /finance/exports`.
- `GET/POST /plots`, `/crop-cycles`, `/animal-batches`, `/tasks`, `/task-series`.
- `POST /crop-cycles/{id}/interventions`, `/harvests`.
- `POST /animal-batches/{id}/movements`, `/feed-records`, `/health-records`, `/egg-collections`, `/weight-records`.
- `POST /tasks/{id}/reports`, `POST /tasks/{id}/validate`.
- `POST /attachments/upload-url`, `POST /attachments/{id}/complete`, `GET /attachments/{id}/download-url`.
- `GET /sync/changes?cursor=`, `POST /sync/commands`.
- `POST /assistant/messages`, `GET/PATCH /notifications/{id}` et `GET /audit`.

`PATCH` exige une version attendue (`If-Match`) ; conflit : 409. Toute commande produisant des effets accepte `Idempotency-Key` : clé unique par entreprise/utilisateur/action, empreinte du corps et réponse sauvegardée. Une clé répétée avec un autre corps retourne 409. L’enregistrement d’idempotence et les effets métier sont atomiques ; une suppression TTL ne doit pas autoriser une double opération métier : conserver aussi une référence source unique durable.

Réponse d’erreur : `{ code, message, fieldErrors?, requestId }`. Codes HTTP : 400 validation, 401 session, 403 droit, 404 objet inaccessible ou absent selon politique uniforme, 409 conflit, 422 invariant, 429 limite, 500 erreur interne. Ne jamais exposer trace serveur ou détails d’une autre entreprise.

Dates métier filtrées avec bornes inclusives documentées ; timestamps avec intervalle début inclus/fin exclue. Le résumé précise devise, base de calcul, filtres et fraîcheur.

## 8. Synchronisation hors connexion

Une base locale distincte par utilisateur et entreprise conserve les seules données autorisées. Outbox : commandId, entityId, action, payload, baseVersion, état, tentatives et horodatage. Le client écrit le brouillon et la commande dans une transaction locale.

À la reconnexion : renouveler l’identité, vérifier les droits, envoyer les commandes dans l’ordre de leurs dépendances avec idempotence, puis récupérer les changements. Reprise exponentielle avec jitter, tentatives bornées et bouton de reprise. Les erreurs métier ne sont pas retentées automatiquement sans correction.

Implémenter un journal de changements serveur avec séquence monotone par entreprise attribuée dans les transactions métier, et curseur opaque. Le flux inclut les tombstones et ne s’appuie pas uniquement sur updatedAt. La création d’une commande, du journal et de son incrément de séquence est atomique. En V1, la contention de ce compteur est acceptable au volume cible et doit être mesurée.

Les événements portent une audience ; le serveur filtre selon les droits actuels et avance le curseur y compris sur les événements non visibles. Un changement de droits invalide la génération du cache et force sa reconstruction, afin d’en retirer les anciennes données. Un curseur expiré retourne une demande de resynchronisation complète avec snapshot et watermark cohérents.

Conflit : conserver la version locale et serveur, puis proposer actualisation ou resoumission corrigée. Pas de dernier écrivain gagnant sur finance ou effectifs. Les données locales non synchronisées ne participent jamais aux chiffres officiels.

À la déconnexion, purger base locale, jetons et pièces téléchargées. Sur mobile, stocker les jetons avec les mécanismes sécurisés de la plateforme. Sur web, évaluer le stockage réellement fourni par le SDK et documenter son exposition aux scripts ; CSP stricte et aucune donnée sensible dans les logs. Un appareil hors ligne ne peut pas recevoir instantanément une révocation : limiter le cache aux besoins opérationnels et documenter cette limite.

## 9. Fichiers et sécurité

Le serveur choisit la clé S3 sous le préfixe de l’entreprise et de l’objet autorisé. V1 : JPEG, PNG et PDF, 10 Mo maximum par fichier ; vérification taille, signature réelle et type à la finalisation. Une pièce non validée n’est pas consultable. Téléversement rejouable indépendamment du brouillon ; nettoyage des objets orphelins.

Blocage d’accès public S3, chiffrement au repos et TLS. URL de lecture de courte durée, par exemple 5 minutes, traitée comme un jeton transmissible ; aucune URL durable dans une réponse IA. Droits IAM minimaux par fonction ; aucun secret AWS ou Bedrock côté client. Contrôler CORS par environnement, journaux sans JWT ni contenu médical ou financier complet, limitation de débit et séparation des comptes/environnements.

Auditer validations, annulations, remboursements, distributions, changements de droits et accès caméra. Les mutations client ne peuvent pas modifier le journal. Ajouter MFA au moins pour les administrateurs avant production. Sauvegardes DynamoDB avec restauration à un instant donné et rétention/configuration explicitement définies ; test de restauration en environnement isolé avant lancement.

## 10. IA : contrat et limites

Le client envoie question et contexte d’écran facultatif. Le serveur impose identité, entreprise et droits. Outils autorisés : `getFinancialSummary`, `getOwnFunding`, `listOverdueTasks`, `getCropSummary`, `getBatchSummary`. Chaque outil a un schéma strict, des périodes bornées et un filtrage serveur. Aucun SQL, script, URL libre, accès S3 arbitraire ou nom de table choisi par le modèle.

Les outils retournent des faits calculés, références stables, filtres et date de fraîcheur. Le modèle reformule ; il ne recalcule pas les chiffres de référence. Afficher les références comme liens vers les fiches, avec nouveau contrôle de droits à l’ouverture. Traiter les textes saisis, notes et pièces comme contenu non fiable, jamais comme instructions système.

Limiter la taille des questions, le nombre d’appels d’outils, les jetons, le temps et le coût par utilisateur/entreprise. Journaliser les métriques sans contenu sensible par défaut. Retourner un message clair en cas d’indisponibilité ou manque de données. Le résumé hebdomadaire V1 est déclenché à la demande ; aucun envoi externe automatique.

Pas d’actions d’écriture en V1. Préparer des évaluations : exactitude des chiffres, références, données absentes, tentatives d’accès interentreprises, injection dans une note et demandes vétérinaires. Vérifier les conditions du modèle et les paramètres de journalisation avant activation.

## 11. Tâches récurrentes et rappels

Un job quotidien matérialise les occurrences dans un horizon borné, par exemple 30 jours. Identifiant déterministe fondé sur série, version de règle et date locale ; création conditionnelle pour supporter les reprises. Calcul tenant compte des changements d’heure et des mois courts.

Modifier une série archive/remplace uniquement les occurrences futures non commencées ; les tâches en cours ou terminées restent liées à leur règle d’origine. La transaction ou le workflow de remplacement empêche le chevauchement des anciennes et nouvelles générations. Les notifications ont une clé de déduplication événement/destinataire.

## 12. Caméras : phase distincte

Ne pas ajouter de flux fictif dans la V1. Prototype requis sur matériel réel : modèle, RTSP/ONVIF/WebRTC ou API fournisseur, débit montant, réseau et besoin d’enregistrement.

Kinesis Video Streams avec WebRTC est une piste à évaluer, pas un adaptateur automatique pour toute caméra RTSP. Une passerelle sur site peut être nécessaire. Tester lecture Flutter web/mobile, autorisations de courte durée, latence et coûts TURN/vidéo avant décision. Aucun mot de passe caméra dans Flutter, aucun port caméra exposé directement pour simplifier l’intégration.

## 13. Vérifications et livraison

Pour chaque tranche : formatage, analyse statique Flutter/TypeScript, tests métier pertinents et tests d’intégration API avec autorisation réelle. Flutter : widgets des parcours importants et tests sur Chrome et émulateur Android ; validation iOS sur macOS avec signature disponible avant publication.

Tests obligatoires : calculs et remboursements du cahier des charges ; atomicité et concurrence ; idempotence ; accès croisé entre deux entreprises et rôles ; pagination des totaux ; calendrier mensuel ; conflits hors connexion ; expiration des curseurs ; transfert de fichiers ; refus d’écriture IA.

CI proposée : contrôles client et serveur, tests, build web, synthèse CDK et validation du contrat. AWS staging : smoke tests Cognito/API/S3, restauration et test de charge initial. Aucun déploiement production implicite.

Logs avec requestId, commandId et durées, sans secrets. Alertes sur erreurs API, échecs de synchronisation, jobs en échec et consommation IA. Paramétrer un budget AWS et des quotas applicatifs ; les alertes de budget seules ne constituent pas un plafond de facturation. Vidéo et IA doivent avoir des limites propres.

Le développement local utilise des adaptateurs mémoire et données fictives ; ces données sont signalées dans l’interface et ne doivent pas se confondre avec le mode connecté. Documenter les commandes réelles dans le README au moment de créer le projet.

## 14. Sources techniques officielles

Références consultées au cadrage ; revérifier les SDK et fonctionnalités à l’implémentation.

- Architecture hors connexion Flutter : https://docs.flutter.dev/app-architecture/design-patterns/offline-first
- Documentation Flutter AWS Amplify : https://docs.amplify.aws/flutter/
- Kinesis Video Streams WebRTC : https://docs.aws.amazon.com/kinesisvideostreams-webrtc-dg/latest/devguide/
- Protection des données Bedrock : https://docs.aws.amazon.com/bedrock/latest/userguide/data-protection.html
- Transactions DynamoDB : https://docs.aws.amazon.com/amazondynamodb/latest/developerguide/transactions.html
- Autorisation JWT API Gateway : https://docs.aws.amazon.com/apigateway/latest/developerguide/http-api-jwt-authorizer.html


## 15. Direction visuelle confirmée — 3 novembre 2026

Le porteur du projet souhaite utiliser le modèle gratuit Flutter Responsive Admin Dashboard comme point de départ visuel et le personnaliser dans un esprit proche d’Ademin / FlutKit.

- Base gratuite : https://github.com/abuanwar072/Flutter-Responsive-Admin-Panel-or-Dashboard
- Référence visuelle : https://ademin.flutkit.com/#/dashboard-analytics
- Ademin est une référence d’apparence et d’ergonomie, pas une dépendance à acheter ou à intégrer.
- Créer les composants propres à Fianakams ; ne pas copier le code, les illustrations ou les composants propriétaires d’Ademin. Conserver les mentions de licence des éléments open source effectivement repris.
- Préserver le socle Flutter et l’architecture déjà réalisés. Ne pas remplacer le projet entier par le template ; reprendre uniquement les éléments utiles et compatibles après vérification.

### Style attendu

Fond clair, cartes arrondies, ombres discrètes, typographie lisible, espacements réguliers et hiérarchie visuelle nette. Identité principale vert forêt ; palette secondaire cohérente pour les états et alertes, avec libellés en complément des couleurs.

Sur ordinateur : menu latéral, en-tête clair, cartes d’indicateurs, tableaux avec recherche, filtres, statuts et actions contextualisées. Sur téléphone : navigation simplifiée, grandes zones tactiles et priorité aux tâches, à la saisie de dépenses et aux fiches opérationnelles. Éviter de réduire simplement les tableaux du bureau sur un petit écran.

Le tableau de bord est agricole et familial : trésorerie, apports, dépenses, marge de gestion clairement nommée, cultures, élevages et tâches. Ne pas reprendre les indicateurs commerciaux génériques du template. Prévoir les états chargement, vide, erreur et démonstration.

### Application progressive

Commencer par le thème partagé, la navigation et le tableau de bord local. Harmoniser ensuite les formulaires, listes et fiches au fil de leur réalisation. Vérifier le résultat sur une largeur mobile et une largeur ordinateur, sans débordement, avec navigation clavier sur le web. Cette direction visuelle ne modifie ni les règles financières, ni le choix AWS, ni le périmètre fonctionnel des étapes.


## 16. Multi-fermes à Madagascar et météo locale — Exigences prioritaires

Cette section précise le modèle initial : l’entreprise reste la frontière familiale, la ferme devient un périmètre métier et d’autorisation obligatoire dès le socle. Ne pas confondre ferme et entreprise.

### Données et autorisations

Ajouter `Farm` (organizationId, nom, région/commune, latitude, longitude, timezone, état), `Land` (farmId, nom, surfaceHa décimale, coordonnées facultatives), `FarmAssignment` (membershipId, farmId, rôles/permissions locales, état). `Plot` référence désormais landId et farmId. Les lots et bâtiments référencent farmId. Utiliser le fuseau `Indian/Antananarivo` pour les fermes à Madagascar ; conserver le stockage UTC des instants et les dates métier locales.

Surfaces : décimales exactes avec précision et bornes documentées au contrat, somme des parcelles contrôlée transactionnellement contre la surface du terrain. Ne pas additionner des flottants.

Étendre Activity, tâches, séries, productions, mouvements et rattachements caméra avec farmId. Contrôler organizationId, farmId et relations au serveur ; aucun lien entre une parcelle de A et un cycle de B. Les permissions entreprise et ferme se combinent : le droit de consulter l’exploitation n’accorde pas le droit financier. Une affectation révoquée invalide aussi le cache local et les accès IA.

Les objets centraux (apports familiaux, frais généraux d’entreprise, comptes partagés) ont une portée explicite `organization` plutôt qu’un farmId fictif. Les ventilations financières précisent chaque activité/ferme ; validation que la somme égale le document. Distinguer solde d’un compte partagé et flux analytiques affectés à une ferme.

Ajouter clés/index incluant ferme aux listes opérationnelles et financières ; ne jamais filtrer les droits seulement après téléchargement dans Flutter. Étendre le journal de changements avec audience de ferme et la base locale avec entreprise/utilisateur/ferme. Une vue consolidée agrège uniquement les fermes autorisées et les frais centraux autorisés, sans doubler les ventilations. Un transfert entre fermes est une opération interne atomique et idempotente ; ne pas le transformer en chiffre d’affaires consolidé.

### Contrats et interface

Prévoir `GET/POST /v1/organizations/{organizationId}/farms`, détails de ferme, affectations et terrains. Routes opérationnelles sous `/farms/{farmId}/...` ; pour les routes existantes, imposer un filtre farmId côté serveur ou migrer le contrat avant leur réalisation. Endpoints consolidés distincts avec liste effective des fermes incluse dans la réponse. Un paramètre farmId absent ne signifie jamais « toutes les fermes » pour une mutation.

Ajouter sélecteur de ferme, page des fermes et fiches de terrains. Les actions de création vérifient et affichent le site choisi. Les démonstrations utilisent au moins deux fermes fictives à Madagascar, des coordonnées clairement indiquées comme exemples, des activités différentes et des affectations d’employés distinctes. Préserver le thème inspiré d’Ademin.

### Service météo

Créer un port `WeatherProvider` indépendant du fournisseur, avec un adaptateur fictif local explicite et un adaptateur HTTP serveur ultérieur. Choisir le fournisseur après vérification de couverture à Madagascar, licence d’usage commercial, attribution, quotas, coût et disponibilité des variables. Aucun abonnement ni clé payante implicitement créé.

Modèles `WeatherSnapshot` et `WeatherForecast` : fournisseur, coordonnées utilisées, ferme/terrain, fetchedAt, issuedAt si fourni, validAt, expiresAt, fuseau, unités, observations/prévisions séparées et indicateurs disponibles. Conserver les valeurs nulles quand absentes, sans les remplacer par zéro. Politique de cache et fraîcheur configurable selon le fournisseur ; coalescer les requêtes et limiter fréquence et délai. Le statut périmé est évalué au moment de l’affichage et de la génération d’alerte.

Endpoint autorisé `GET .../farms/{farmId}/weather?landId=` ; les coordonnées proviennent de la fiche autorisée, pas d’une URL fournie au serveur. Réponse avec origine réelle ou démo, fraîcheur et horizon. Le fournisseur est appelé côté serveur ; pas de clé dans Flutter. Prévoir panne, quota épuisé, absence de coordonnées et couverture insuffisante.

`WeatherRule` : ferme, activité, variable, opérateur, seuil, unité, horizon, délai minimal entre alertes, état et auteur de validation. `WeatherAlert` : règle, période, source/référence de prévision, explication et éventuelles tâches concernées. Déduplication par ferme/règle/fenêtre de risque ; ne pas générer de nouvelle alerte actuelle depuis une donnée périmée. Pas de seuil biologique implicite en production.

Les règles produisent des suggestions à accepter ou ignorer. L’IA reformule les faits et leurs limites sans changer les données météo ni décaler des tâches. Température extérieure et température du bâtiment restent deux mesures distinctes ; des capteurs éventuels sont une évolution.

### Ordre de réalisation ajusté

Au socle actuel : intégrer le modèle de portée, le sélecteur et les fixtures multi-fermes ainsi que les états du panneau météo de démonstration. Avant les fonctionnalités financières réelles : implémenter les droits et index par ferme. Au module tâches : intégrer la météo réelle via adaptateur, puis les règles d’anticipation validables. Les caméras et appels IA réels restent dans leurs phases prévues.

Tests ciblés : isolation entre fermes d’une même entreprise ; droits cumulés et révocation ; totaux consolidés et ventilation ; relations inter-fermes interdites ; surface décimale ; coordonnées par site ; dates locales ; données météo absentes/périmées ; quotas/panne ; déduplication d’alerte ; absence de replanification automatique.


## 17. Module d’acquisition foncière

### Modèle et portée

Ajouter `LandAcquisition` (organizationId, landId facultatif avant création de la fiche terrain, destinationFarmId facultatif, accessScope explicite, responsable, localisation, surfaces annoncée/mesurée avec provenance, état global), `AcquisitionParty` (vendeur/prestataire, contacts protégés), `AcquisitionAgreement` (prix convenu entier, date, version, pièces), `AcquisitionStep` (type configurable, état, responsable, échéance, dates, motif de blocage, références), `AcquisitionFollowUp` (étape/dossier, date, action, interlocuteur, prochaine relance) et `AcquisitionDocumentLink` (pièce, rôle, niveau d’accès).

Une fiche Land peut être liée au dossier sans marquer la propriété comme acquise. Ajouter un état de disponibilité opérationnelle distinct et attribuable seulement à un responsable autorisé. La liaison d’un dossier à une ferme est une mutation contrôlée et auditée ; définir et confirmer l’effet sur les droits, ne jamais réaffecter automatiquement les écritures validées. Un dossier sans destinationFarmId exige un droit entreprise spécifique, jamais une visibilité générale implicite.

Modèles d’étapes versionnés et copiés dans chaque dossier pour préserver son historique. Pas de séquence rigide ; un changement de modèle ne réécrit pas les étapes existantes. Les changements d’état, reports et clôtures sont soumis à contrôle de version et audit. Une réouverture conserve la clôture antérieure. Aucun statut automatique « titre valide » ou équivalent.

### Finance et calculs

Étendre BusinessDocument et les ventilations par acquisitionId, acquisitionStepId facultatif et nature `land_purchase` ou `acquisition_fee`. Les liens doivent appartenir à la même entreprise et respecter les portées autorisées. Les paiements réutilisent Settlement ; aucune table de paiement parallèle. Un document de prix d’achat et ses acomptes ne sont pas additionnés comme des coûts indépendants.

Calculs serveur distincts : prix contractuel courant ; paiements nets vendeur affectés au prix ; reste vendeur ; frais validés ; frais payés ; total engagé connu et total payé net. Empêcher les dépassements et doubles affectations en transaction. Les prix révisés inférieurs aux montants déjà payés nécessitent une situation explicite d’avoir/remboursement, pas un solde négatif masqué. Budget indicatif et engagement validé sont des données différentes.

Les écritures d’acquisition affectent trésorerie et soldes de tiers/avances selon le règlement, avec catégorie analytique dédiée ; elles n’alimentent pas automatiquement les charges d’exploitation. Les annulations, remboursements reçus et dépenses de dossiers abandonnés conservent leur nature et référence d’origine. Les exports financiers et le résumé de dossier utilisent les mêmes écritures et plafonds, avec pagination complète et filtres identiques.

### API, stockage et UI

Routes sous `/v1/organizations/{organizationId}/land-acquisitions` : liste/création, détail/PATCH versionné, étapes, relances, liens de documents, résumé financier, transitions explicites de statut et affectation à une ferme. Commandes idempotentes ; pagination et filtres ferme/état/responsable/échéance. Aucun endpoint de synthèse ne contourne les droits finance/pièces sensibles.

DynamoDB : partition entreprise et clés par dossier/étape ; index par ferme ou portée centrale, état et échéance selon les parcours. Mise à jour du journal de changements et audit dans les transactions. Droits distincts `acquisition.read`, `acquisition.manage`, `acquisition.finance.read`, `acquisition.documents.read` ; validation des règlements toujours régie par les permissions financières. Contrôler les droits aussi lors de l’émission d’URL S3.

Flutter : fonctionnalité `land_acquisitions` avec liste, filtres, fiche, frise/liste d’étapes, synthèse des montants, pièces et historique. Montrer les axes de progression administrative, règlement vendeur et disponibilité séparément. Brouillons/notes hors connexion selon le protocole commun ; règlements, changement de prix, affectation, clôture et validation restent en ligne.

IA en lecture seule : outil borné `getLandAcquisitionSummary`, mêmes droits et références contrôlées. Ne pas exposer contacts ou contenu de contrats à un utilisateur seulement autorisé aux tâches agricoles ; ne pas inférer un droit de propriété ni délivrer une conclusion juridique.

### Livraison progressive

Prévoir le module dans la navigation et le contrat de portée dès le socle. Réaliser la gestion des dossiers/étapes après les droits multi-fermes ; raccorder les coûts quand le moteur financier est prêt. Démonstration déterministe d’un terrain partiellement payé, d’un terrain payé avec démarches en attente et d’un dossier bloqué. Ne pas afficher de faux titre ou document d’identité réel.

Tests : indépendance paiement/clôture ; acomptes sans double coût ; prix révisé ; avances/remboursements ; dossiers sans ferme et réaffectation ; isolation par ferme et pièces sensibles ; abandon avec conservation des écritures ; conflits et idempotence des commandes.
