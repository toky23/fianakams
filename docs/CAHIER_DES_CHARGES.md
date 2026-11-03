# Fianakams — Cahier des charges fonctionnel

Version 1.0 — 2 novembre 2026 — Document de cadrage à valider au fil du projet.

## 1. Vision et objectifs

Fianakams est une application familiale de gestion d’une entreprise agricole, accessible sur Android, iOS et le web. Elle centralise les apports familiaux, les mouvements d’argent, les cultures, les élevages de poules et de porcs, ainsi que le travail des employés. Une IA aide à consulter et résumer les informations autorisées.

Le produit doit permettre de comprendre qui a apporté combien, où va l’argent, ce que produit chaque activité et quels travaux restent à réaliser. Il conserve un historique fiable des décisions et opérations.

Il s’agit d’une gestion financière interne. La comptabilité légale, les déclarations fiscales, la paie réglementaire et les calculs automatiques de droits au capital sont hors périmètre.

## 2. Hypothèses de départ

- Une entreprise familiale au lancement, regroupant plusieurs fermes situées à différents endroits à Madagascar. Chaque ferme possède ses terrains, parcelles, bâtiments, activités et affectations d’employés ; les superficies peuvent couvrir plusieurs hectares.
- Une devise unique par entreprise, choisie lors de la configuration ; aucune devise présumée. Pas de conversion monétaire en V1.
- Une langue initiale : français. Préparer la traduction sans la réaliser dès le départ.
- Fuseau horaire de l’exploitation configurable, indépendant de celui du téléphone.
- Utilisation possible avec une connexion intermittente.
- Apports, prêts, remboursements et distributions sont enregistrés manuellement et validés par un administrateur.
- Aucun pourcentage de propriété n’est déduit automatiquement d’un apport.

## 3. Utilisateurs et accès

Les rôles sont cumulables dans une entreprise. Les droits sont vérifiés côté serveur.

- Administrateur : paramètres, invitations, droits, validation financière, clôture des périodes, consultation globale et journal des modifications.
- Membre familial : consultation des tableaux financiers globaux si autorisé, de ses propres apports et remboursements ; proposition d’une dépense. Les données financières des autres membres nécessitent un droit explicite.
- Responsable d’exploitation : gestion des parcelles, cycles, élevages et tâches ; saisie des dépenses de ses activités. Pas de validation financière ni de consultation des apports familiaux par défaut.
- Employé : tâches attribuées et informations opérationnelles nécessaires ; compte rendu, photos et quantités. Aucun accès financier par défaut.
- Accès aux caméras : autorisation distincte, jamais obtenue implicitement par le statut d’investisseur.

Les invitations et changements de droits nécessitent une connexion. Un compte désactivé ne doit plus pouvoir synchroniser ni consulter le serveur.

## 4. Périmètre de la première version

### F-01 — Entreprise et utilisateurs

Créer l’entreprise, configurer devise et fuseau, inviter les utilisateurs, attribuer les rôles, désactiver un accès. La création du premier administrateur suit un parcours contrôlé.

### F-02 — Apports et relations financières familiales

Enregistrer membre, date, montant, nature (capital, prêt, avance), compte de destination, objet et justificatif. Consulter les totaux par membre et nature. Relier les remboursements aux prêts ou avances concernés. Ne pas permettre de rembourser plus que le solde restant sans opération distincte explicitement justifiée.

Une avance peut être une somme versée à l’entreprise ou une dépense payée personnellement pour son compte. Ces cas sont distingués pour éviter de comptabiliser deux fois la charge.

### F-03 — Dépenses, ventes et règlements

Créer une dépense ou vente avec date, catégorie, activité, quantité facultative, montant, tiers et justificatif. Distinguer le document commercial et ses règlements : non réglé, partiellement réglé, réglé. Autoriser plusieurs règlements et plusieurs comptes (caisse, banque, mobile money).

Toute opération suit les états brouillon, soumise, validée ou rejetée. Seules les opérations validées alimentent les indicateurs officiels. Une opération validée est corrigée par une annulation ou contre-opération liée, jamais effacée silencieusement.

Un transfert entre deux comptes internes ne constitue ni une recette ni une dépense. Les soldes initiaux sont saisis explicitement et tracés.

### F-04 — Tableau de bord financier

Afficher trésorerie par compte, apports par membre et nature, ventes, dépenses d’exploitation, créances clients, dettes fournisseurs, avances à rembourser et distributions.

Indicateurs distincts :

- Trésorerie : soldes initiaux + encaissements effectifs − décaissements effectifs, tous types de flux compris.
- Marge de gestion simplifiée : ventes validées − charges d’exploitation validées, selon la date d’activité des documents, même si leur règlement est incomplet.
- Flux net d’exploitation : règlements de ventes − règlements de charges d’exploitation.

La marge simplifiée n’est pas un bénéfice comptable : elle ne tient pas compte automatiquement de la variation des stocks, des amortissements ou des produits non vendus. Les achats d’équipement sont affichés séparément. Les apports, remboursements de prêts, transferts et distributions sont exclus de la marge.

La famille saisit une enveloppe de bénéfice distribuable après examen des résultats ; aucune distribution automatique basée sur la marge affichée. Une distribution ne peut pas rendre un compte négatif sans autorisation explicite et justification.

Filtrer par période, activité, parcelle, cycle ou lot. Une dépense partagée est ventilée en montants dont la somme égale le total ; elle ne doit jamais être comptée plusieurs fois. Export CSV des données autorisées.

### F-05 — Parcelles et cycles de culture

Créer les champs (nom, surface, unité, emplacement facultatif), puis leurs cycles de culture (espèce, variété, dates prévues et réelles, état). Historiser les changements sans remplacer les anciens cycles.

En V1, une parcelle possède au maximum un cycle actif. Pour des cultures simultanées, utiliser des sous-parcelles distinctes. Rattacher interventions, tâches, dépenses et récoltes au cycle. Une récolte enregistre date, quantité, unité et pertes ; elle ne devient une recette qu’à la vente.

### F-06 — Tâches et travail quotidien

Créer tâches ponctuelles ou récurrentes avec responsable, activité, priorité, échéance et instructions. Récurrence quotidienne, hebdomadaire ou mensuelle selon le fuseau de l’exploitation.

États : à faire, en cours, soumise à validation, terminée, annulée. L’employé ajoute son compte rendu, les quantités et photos ; le responsable valide ou demande une correction. Afficher les tâches en retard.

Chaque occurrence récurrente conserve son propre historique. Une modification de série s’applique aux occurrences futures sans réécrire les tâches terminées. Si un jour mensuel n’existe pas, utiliser le dernier jour du mois.

### F-07 — Poules et porcs

Gérer les animaux par lot : espèce, bâtiment, date d’entrée, effectif initial et responsable. Historiser achats, naissances, décès, ventes et transferts ; interdire un effectif négatif. Le suivi individuel détaillé est une évolution.

Enregistrer alimentation distribuée, vaccins, soins, observations et rappels. Suivre les œufs par date pour les poules et les pesées pour les porcs. Les soins sont des relevés ou consignes humaines ; l’application ne prescrit pas de traitement.

Une vente peut générer un mouvement d’effectif et un document de vente liés. La saisie répétée de cette vente ne doit pas diminuer deux fois le lot.

### F-08 — Assistant IA

Proposer une interface de questions et un résumé hebdomadaire à la demande. Exemples : « Quels sont mes apports ? », « Combien a coûté ce lot ? », « Quelles tâches sont en retard ? ».

L’IA utilise uniquement les données accessibles à la personne connectée. Elle précise période, filtres, date de fraîcheur et références des éléments utilisés. Les calculs financiers proviennent du serveur ; le modèle formule l’explication. Il indique les données absentes et refuse de conclure sans éléments suffisants.

Aucune validation, distribution, modification de droits ou prescription vétérinaire par l’IA. L’IA est disponible en ligne ; une indisponibilité ne bloque pas les autres modules.

### F-09 — Mode hors connexion

Consulter les dernières tâches et fiches opérationnelles téléchargées ; créer des comptes rendus et brouillons de dépenses avec photos en attente. Montrer clairement les éléments locaux, en synchronisation, synchronisés ou en conflit.

Validation financière, règlements, distributions, modifications d’effectif et changements de droits nécessitent une connexion en V1. Après reconnexion, les brouillons ne doivent pas se dupliquer. Un conflit est présenté à l’utilisateur sans écrasement silencieux.

### F-10 — Notifications

Centre de notifications dans l’application pour les tâches attribuées, échéances et rappels de soins saisis par les responsables. Notifications système et courriels de synthèse dans une phase ultérieure. Les invitations peuvent être envoyées par courriel dès la V1.

## 5. Évolutions prévues

### Stocks

Articles, unités, achats, consommations, ajustements et seuils d’alerte. Un achat crée une dépense une seule fois ; sa consommation ne crée pas une seconde charge. La valorisation comptable des stocks nécessite un cadrage distinct.

### Caméras

Inventorier matériel, protocoles, connexion et droits ; réaliser un prototype avec une caméra réelle avant de fixer la solution. Objectif initial : ouvrir le direct autorisé par site ou bâtiment. Historique vidéo, stockage cloud et alertes avancées dépendent du matériel et d’un budget validé.

Pas de promesse de compatibilité universelle, de reconnaissance faciale ni d’analyse automatique des employés. Définir les personnes autorisées et la durée de conservation avant enregistrement vidéo.

### IA complémentaire

Saisie vocale, extraction de factures avec confirmation humaine, alertes sur anomalies selon des règles vérifiables. Analyse vidéo uniquement après définition d’un besoin mesurable et d’un budget.

## 6. Écrans attendus

Connexion et récupération de compte ; configuration et invitations ; tableau de bord ; finances et détail d’opération ; fiche membre ; parcelles et historique des cycles ; lots et événements ; mes tâches et calendrier ; assistant IA ; notifications ; paramètres et journal d’audit. Sur mobile, privilégier saisie rapide et photos ; sur web, filtres et consultation détaillée. Les caméras et stocks ne sont pas affichés comme fonctionnels avant leur réalisation.

## 7. Qualité attendue

- Mise en page adaptée au téléphone et au navigateur, navigation clavier et textes lisibles.
- Contrôles de saisie, messages en français, états vides et erreurs explicites.
- Aucun secret dans l’application ; fichiers privés ; traçabilité des opérations sensibles.
- Affichage de la date de dernière synchronisation et du caractère provisoire des chiffres locaux.
- Sauvegarde quotidienne des données serveur et procédure de restauration vérifiée avant production.
- Objectif initial : 50 utilisateurs, 10 sessions simultanées et 100 000 événements métiers. À confirmer par mesure ; ce ne sont pas des limites commerciales garanties.
- Objectif de réponse : 95 % des lectures courantes sous 2 secondes hors réseau lent ; traitement IA avec progression et possibilité de réessayer.

## 8. Scénarios de recette prioritaires

1. Un apport de 1 000 augmente le compte de trésorerie de 1 000, sans augmenter la marge.
2. Une vente de 300 réglée à hauteur de 100 affiche 200 à recevoir ; la trésorerie augmente de 100 et les ventes de 300.
3. Une dépense de 80 payée personnellement crée une charge de 80 et une dette envers le membre. Son remboursement diminue la trésorerie et la dette, sans nouvelle charge.
4. Une dépense ventilée 60/40 entre deux activités conserve un total global de 100.
5. Deux utilisateurs tentent de rembourser le même solde : le serveur empêche un dépassement.
6. Un employé ne peut consulter ni les finances ni leurs résumés par l’IA, même en appelant directement le serveur.
7. Un compte rendu créé hors connexion se synchronise une seule fois ; les photos restent en attente si leur transfert échoue.
8. Une vente de trois porcs diminue le lot de trois une seule fois, même après une tentative répétée.
9. Une nouvelle culture conserve l’historique de la précédente ; un second cycle simultané est refusé sur la même parcelle.
10. Une tâche mensuelle prévue le 31 est créée le dernier jour de février, une seule fois.
11. Une opération validée corrigée reste visible avec sa contre-opération et son auteur.
12. Les totaux du tableau de bord, de l’export et des réponses IA concordent pour une même période et les mêmes droits.

## 9. Points à confirmer avant les modules concernés

Pays d’exploitation, devise et fuseau ; qualité du réseau et appareils utilisés ; membres autorisés à consulter les finances globales ; comptes de trésorerie ; règles de distribution ; catégories et unités ; volume de parcelles et d’animaux ; matériel des caméras ; région AWS et budget mensuel. Ces choix ne bloquent pas la rédaction ni le socle local, mais les valeurs ne doivent pas être inventées en production.


## 10. Gestion multi-fermes et météo — Exigence confirmée le 3 novembre 2026

Cette section complète et précise les exigences précédentes. Le multi-fermes fait partie du socle V1, pas d’une évolution facultative.

### Organisation géographique et fonctionnement indépendant

Hiérarchie : entreprise familiale → fermes → terrains → parcelles → cycles de culture. Les bâtiments et lots d’animaux sont rattachés à une ferme. Un terrain peut être destiné aux cultures, à l’élevage ou à plusieurs usages ; une ferme n’est pas obligée de pratiquer toutes les activités.

Chaque ferme possède une fiche : nom, commune/région, emplacement GPS, fuseau et état. Chaque terrain possède sa superficie en hectares (valeurs décimales autorisées), un nom et un emplacement ; les parcelles le subdivisent. Contrôler la somme des superficies des parcelles par rapport au terrain. Le contour cartographique des terrains est une évolution ; les coordonnées et superficies suffisent en V1.

Chaque ferme se gère séparément : employés et responsables affectés, tâches, calendriers, cycles, lots, productions, dépenses et recettes. Un employé peut être affecté à plusieurs fermes avec des droits distincts. L’accès à une ferme ne donne pas accès aux autres. Les droits de gestion financière et de consultation consolidée restent explicites.

Un sélecteur de ferme est visible dans l’application. Une vue « Toutes les fermes » est réservée aux utilisateurs autorisés et indique clairement les sites inclus. Les opérations se saisissent dans une ferme précise ; aucune attribution implicite à partir du dernier écran visité.

### Finances par ferme et consolidation

Chaque activité et ventilation financière porte sa ferme. Les frais centraux, apports familiaux et comptes de trésorerie peuvent rester au niveau de l’entreprise ; une affectation explicite indique leur destination éventuelle. Aucun financement ne devient une recette d’exploitation.

Les tableaux de bord permettent d’examiner chaque ferme et de consolider celles autorisées. Les charges partagées sont ventilées une seule fois. Les transferts d’argent, stocks ou animaux entre fermes sont tracés sans créer de ventes ou charges externes fictives ; les transferts restent hors du chiffre d’affaires consolidé. Les comptes partagés sont identifiés et leur solde global n’est pas présenté comme le solde propre de chaque ferme.

### Météo locale et anticipation des tâches

Afficher la météo selon les coordonnées de la ferme, avec possibilité de localisation distincte d’un terrain éloigné. Présenter température, humidité, pluie prévue et probabilité si disponible, vent et horizon des prévisions. Afficher source, localisation, heure de mise à jour et unités. Une prévision est clairement distinguée d’une observation.

Présenter aujourd’hui, les prochaines heures et les prochains jours selon les données disponibles. Si une donnée manque ou est ancienne, le signaler ; ne jamais présenter une ancienne prévision comme actuelle. Sans réseau, afficher la dernière copie datée. Une panne météo ne bloque pas la saisie des tâches.

Aider les responsables à anticiper : vérifier l’arrosage ou replanifier une intervention devant un risque de pluie ; vérifier ombrage, eau et ventilation des poules pondeuses devant une chaleur prévue ; vérifier drainage et abris devant de fortes pluies. Ces éléments sont des suggestions soumises au responsable, pas des ordres automatiques ni des prescriptions vétérinaires. Les prévisions extérieures ne mesurent pas la température réelle dans un poulailler.

Les seuils et délais d’alerte sont configurables par ferme et activité, et validés par le responsable. Aucune valeur agronomique ou vétérinaire universelle n’est inventée. L’IA peut expliquer une alerte à partir des prévisions et tâches autorisées, avec références et limites ; les règles de détection restent déterministes et vérifiables. Aucune tâche existante n’est déplacée ou annulée sans validation humaine.

### Recette supplémentaire

- Un employé de la ferme A ne peut lire les tâches, documents, météo contextualisée ou réponses IA privées de la ferme B.
- Un responsable affecté aux fermes A et B voit les deux selon ses droits ; la vue consolidée n’inclut aucun autre site.
- Deux fermes peuvent avoir des activités et employés différents sans obligation de données communes.
- Un terrain de 12,5 ha et ses parcelles conservent leurs surfaces sans erreur d’arrondi ; un dépassement est refusé.
- Une charge de 100 ventilée entre A et B à 60/40 reste égale à 100 au niveau familial.
- Les météo de deux sites proviennent de leurs coordonnées respectives ; les données fictives restent explicitement signalées.
- Une prévision périmée ou absente n’entraîne ni nouvelle alerte actuelle ni replanification automatique.


## 11. Achats et acquisitions de terrains — Exigence confirmée le 3 novembre 2026

### Objectif et périmètre

Chaque terrain peut posséder un dossier d’acquisition, suivi sur plusieurs mois ou années, depuis la prospection jusqu’à la clôture des démarches. Le paiement du vendeur ne signifie pas que le dossier administratif ou la situation foncière sont finalisés. Ce module suit les faits et documents ; il ne certifie pas la propriété et ne remplace pas un professionnel du foncier.

Les étapes ci-dessous reprennent les besoins exprimés par la famille ; elles ne constituent pas une procédure légale exhaustive ou obligatoire à Madagascar. Leur ordre, leur applicabilité et leurs justificatifs sont configurables selon le terrain et les conseils reçus.

### Dossier par terrain

Créer un dossier avant l’achat effectif : référence interne, nom, localisation, superficie annoncée puis mesurée, ferme de destination si connue, vendeur(s), contact(s), responsable familial, dates, prix convenu, devise de l’entreprise, observations et documents. Conserver séparément superficie annoncée et mesurée et leur provenance. Un terrain en prospection ou en acquisition n’est pas automatiquement déclaré disponible pour l’exploitation.

La ferme de destination peut rester à définir pendant la prospection. Tout dossier doit néanmoins avoir un responsable et un périmètre d’accès explicites. L’affecter ensuite à une ferme ne doit ni déplacer silencieusement les dépenses validées ni élargir automatiquement les accès aux documents sensibles.

### Étapes et état d’avancement

Prévoir un modèle initial modifiable : visite, vérification des documents, accord avec le vendeur, paiements, intervention du notaire, intervention du géomètre, bornage, enregistrement et démarches de titre. Les étapes peuvent être parallèles, répétées ou non applicables ; aucune obligation légale n’est déduite du modèle.

Chaque étape porte un responsable, une échéance facultative, des dates prévues/réelles, un état (à faire, en cours, en attente d’un tiers, bloquée, terminée, non applicable), une raison de blocage et les pièces associées. Conserver rendez-vous, interlocuteurs, références de dépôt/récépissé, actions de relance et historique. Le dossier global peut être en prospection, en étude, en acquisition, en démarches, clôturé, suspendu ou abandonné.

Afficher indépendamment : progression des démarches, situation des paiements au vendeur et disponibilité pour l’exploitation déclarée par un responsable autorisé. Un pourcentage éventuel correspond aux étapes applicables terminées, sans prétendre mesurer une garantie juridique ni la durée restante. Une clôture doit être confirmée explicitement avec motif et références ; elle n’est pas déclenchée par le paiement intégral.

### Dépenses et engagements

Distinguer prix d’achat convenu, paiements au vendeur, frais de notaire, géomètre, bornage, enregistrement, démarches de titre, déplacements et autres frais justifiés. Ces catégories sont configurables et ne définissent aucun tarif réglementaire.

Suivre budget prévu, montants engagés/validés, sommes réellement payées, restes à payer et coût total connu du dossier. Afficher le reste à payer au vendeur séparément des frais de démarches. Autoriser acomptes, règlements partiels, paiement personnel avancé par un membre et dépenses sur plusieurs exercices.

Chaque dépense peut être liée au dossier et à une étape, à un tiers et à un justificatif. Utiliser les documents et règlements financiers existants ; ne pas ressaisir ni compter une seconde fois les mêmes montants dans le module acquisition. Un acompte ne crée pas une seconde fois le prix d’achat. Les remboursements d’avances familiales suivent les règles existantes.

Classer les dépenses d’acquisition dans une rubrique séparée des charges d’exploitation agricole : leur paiement modifie la trésorerie, sans être déduit automatiquement de la marge des cultures ou élevages. Cette présentation de gestion ne décide pas du traitement comptable ou fiscal des frais.

Un dossier abandonné conserve les coûts engagés et payés, les remboursements reçus et leur historique. Une révision du prix est versionnée ; les contrats antérieurs et paiements restent consultables. Les remboursements ne sont pas des recettes de vente agricole.

### Écrans et confidentialité

Ajouter « Acquisitions foncières » dans la navigation : liste filtrable par ferme, état, responsable et échéance ; fiche terrain avec synthèse financière, étapes, historique, documents et relances. Une vue entreprise affiche aussi les dossiers sans ferme affectée selon les droits.

Séparer consultation du dossier, modification des étapes, consultation financière, accès aux pièces sensibles et validation des paiements. Les employés n’ont aucun accès par défaut aux contacts vendeurs, contrats et documents fonciers. L’IA ne consulte que les dossiers autorisés, peut résumer les étapes et frais et ne conclut pas à la validité d’un titre.

### Recette

- Un terrain payé intégralement conserve ses étapes de bornage/titre en attente et n’est pas automatiquement clôturé.
- Pour un prix convenu de 1 000, des paiements vendeur de 300 puis 200 affichent 500 payés et 500 restant au vendeur ; des frais distincts de 80 portent les paiements totaux à 580 sans modifier ce reste vendeur.
- Une dépense avancée par un membre puis remboursée n’augmente qu’une fois le coût du dossier.
- Une étape bloquée conserve son motif, ses pièces et ses relances ; un retard ne disparaît pas lors d’une modification.
- Un dossier sans ferme peut être créé par une personne autorisée, puis affecté explicitement.
- Les documents sensibles et coûts d’une ferme inaccessible ne sont pas exposés dans les listes, exports ou réponses IA.
- Un dossier abandonné reste consultable avec ses coûts et éventuels remboursements.
