# Fianakams — Plan de réalisation pour Cursor

## Utilisation

Lire `docs/CAHIER_DES_CHARGES.md` puis `docs/SPECIFICATIONS_TECHNIQUES.md`. Ces documents définissent la cible ; ils ne signifient pas que les fonctionnalités sont réalisées. Implémenter une étape à la fois et maintenir un état d’avancement réel dans le README. Ne pas élargir le périmètre sans nécessité.

## Étape 0 — Socle et preuves techniques

Créer le projet Flutter Android/iOS/web, le backend TypeScript, les contrats et l’infrastructure CDK. Établir les versions compatibles et les commandes de développement. Mettre en place les adaptateurs locaux, le thème, les routes et les états d’erreur.

Valider tôt trois points : stockage Drift sur web/mobile, connexion Cognito sur web/mobile et premier aller-retour API autorisé en staging lorsque les accès AWS sont disponibles. Le mode local doit fonctionner sans compte AWS ; documenter les validations cloud encore manquantes.

Livrable : application lançable avec données fictives explicites, CI initiale et procédure d’installation reproductible.

## Étape 1 — Entreprise et droits

Réaliser création d’entreprise, configuration devise/fuseau, invitations, memberships et autorisations serveur. Créer deux entreprises fictives et vérifier leur isolation. Ajouter journal d’audit et squelette d’idempotence avant les mutations financières.

Livrable : connexions et accès cohérents, tests de refus entre rôles et entreprises.

## Étape 2 — Finance utilisable

Implémenter comptes et soldes initiaux, apports, documents, règlements partiels, dépenses personnelles, remboursements, distributions manuelles, transferts et corrections. Construire tableau de bord et export CSV. Implémenter calculs serveur et transactions avant les graphiques.

Livrable : scénarios financiers du cahier des charges passants, totaux concordants, aucune modification silencieuse d’une opération validée.

## Étape 3 — Parcelles et élevages

Créer parcelles et cycles, interventions et récoltes, lots de poules/porcs et événements. Relier leurs activités à la finance. Empêcher les effectifs négatifs, les ventes dupliquées et les cycles actifs concurrents.

Livrable : historique consultable de chaque parcelle et lot, dépenses et recettes rattachées.

## Étape 4 — Travail et synchronisation

Réaliser tâches, séries, comptes rendus, validation et notifications internes. Ajouter cache local, outbox, journal de changements, conflits, pièces jointes et purge des caches. Les commandes sensibles restent en ligne.

Livrable : scénario complet sans réseau puis reconnexion, avec nouvelle tentative, conflit et révocation de droits testés.

## Étape 5 — Assistant IA

Brancher les outils métier en lecture seule, puis Bedrock. Afficher références, période et fraîcheur. Définir quotas et évaluer les questions autorisées, ambiguës et malveillantes.

Livrable : réponses vérifiables, sans fuite de données ni action financière autonome. L’application reste utilisable si l’IA est indisponible.

## Étape 6 — Préparation à la mise en service

Vérifier les parcours Android, web et iOS, performances, sauvegardes, restauration, MFA admin, budgets, journaux et confidentialité. Remplacer toutes les données fictives dans l’environnement de production. Préparer une démonstration familiale et corriger les problèmes de compréhension.

Livrable : version candidate avec checklist de recette et limites connues. La publication mobile, le déploiement production et les dépenses récurrentes sont des actions distinctes à rendre explicites.

## Étapes ultérieures

Stocks détaillés ; prototype caméra réelle puis intégration autorisée ; notifications système ; extraction de justificatifs et saisie vocale. Ne pas bloquer la V1 sur ces fonctionnalités.

## Prompt de démarrage à coller dans Cursor

> Lis docs/CAHIER_DES_CHARGES.md, docs/SPECIFICATIONS_TECHNIQUES.md et docs/PLAN_IMPLEMENTATION_CURSOR.md. Commence par l’étape 0 uniquement. Inspecte le dépôt et respecte ses instructions existantes. Crée une base Flutter mobile/web et un backend AWS TypeScript modulaire, avec un mode local clairement identifié utilisant des données fictives. Ne déploie pas d’infrastructure payante pour initialiser le projet. Vérifie les versions actuelles dans les documentations officielles et verrouille les dépendances compatibles. Ajoute les contrôles adaptés, exécute ceux disponibles et documente précisément ce qui fonctionne et ce qui reste à vérifier, notamment les intégrations cloud et iOS. N’implémente pas encore les caméras, les stocks avancés ou les appels IA réels.


## Consigne complémentaire — Apparence de l’application

Décision confirmée le 3 novembre 2026 : utiliser le modèle gratuit Flutter Responsive Admin Dashboard comme base visuelle, personnalisé dans un esprit proche d’Ademin / FlutKit. Appliquer la section 15 de `docs/SPECIFICATIONS_TECHNIQUES.md` au socle en cours. Préserver le code déjà développé ; ne pas cloner un nouveau projet par-dessus. Créer une interface propre à Fianakams, avec identité vert forêt, cartes claires, navigation adaptative et tableaux de gestion soignés. Ne pas acheter Ademin ni en reprendre les ressources propriétaires.


## Consigne complémentaire — Plusieurs fermes et météo à Madagascar

Exigence du 3 novembre 2026 : lire la section 10 du cahier des charges et la section 16 des spécifications. L’entreprise familiale possède plusieurs fermes indépendantes dans différents endroits à Madagascar, avec terrains de plusieurs hectares, parcelles, activités et employés propres à chaque ferme. Le multi-fermes fait partie du modèle dès le socle : sélection de ferme, affectations et droits par ferme, données et finances distinctes, consolidation familiale autorisée sans doublons.

Intégrer dès l’étape 0 les modèles de portée, le sélecteur de ferme et au moins deux fermes de démonstration différentes. Préparer une interface météo par site et ses états démo/absence/périmé/erreur ; ne pas présenter de prévisions fictives comme réelles. Le service météo réel et les suggestions validables de tâches seront raccordés lors du module tâches, après choix du fournisseur et des seuils par les responsables. Ne pas réorganiser automatiquement les tâches ni confondre météo extérieure et conditions intérieures des poulaillers.


## Consigne complémentaire — Achat et acquisition de terrains

Lire la section 11 du cahier des charges et la section 17 des spécifications. Ajouter un dossier d’acquisition par terrain avec étapes configurables (visite, paiement vendeur, notaire, géomètre, bornage, enregistrement, titre), états, blocages, relances, responsables et justificatifs. Cette liste représente le processus décrit par l’utilisateur, pas une procédure légale à certifier.

Préparer navigation, modèles et données de démonstration dans le socle ; réaliser les dossiers après les droits multi-fermes et raccorder les dépenses au moteur financier existant. Séparer paiement du vendeur, avancement des démarches et disponibilité opérationnelle du terrain. Suivre prix convenu, acomptes, frais par catégorie/étape, budget, payé et reste à payer, sans compter deux fois le prix et ses règlements ni les avances remboursées. Prévoir les acquisitions sans ferme de destination encore définie avec droits explicites. Aucun paiement effectif ou démarche externe n’est exécuté par l’application au stade de ce module de suivi.
