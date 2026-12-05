import 'package:flutter/foundation.dart';

import '../../../core/domain/decimal.dart';

/// Activité d'un site. Les trois premières valeurs sont les activités agricoles historiques ;
/// les six suivantes (`construction` à `leisure`) décrivent d'autres activités du site.
///
/// Une valeur reconnue n'accorde ni droit, ni accès à un domaine, ni comportement métier : c'est
/// un libellé de lecture. [unknown] représente un texte non reconnu ; il n'est jamais agricole.
enum Activity {
  crops('Cultures'),
  poultry('Poules pondeuses'),
  pigs('Porcs'),
  construction('Construction'),
  lodging('Hébergement'),
  rental('Location'),
  event('Séminaires et événements'),
  catering('Restauration'),
  leisure('Activités de loisir'),
  unknown('Activité non reconnue');

  const Activity(this.label);
  final String label;

  /// Activités agricoles historiques seulement ; [unknown] et les autres activités n'en font pas partie.
  bool get isAgricultural => this == crops || this == poultry || this == pigs;

  /// Lecture stricte, inchangée : seules les trois activités historiques sont acceptées,
  /// toute autre valeur lève une [FormatException]. Utilisée par la météo, dont le contrat
  /// n'admet pas d'autres activités (les tâches ont leur propre lecture à neuf valeurs).
  static Activity fromJson(String value) => switch (value) {
    'crops' => Activity.crops,
    'poultry' => Activity.poultry,
    'pigs' => Activity.pigs,
    _ => throw FormatException('Activité inconnue : $value'),
  };

  /// Lecture tolérante des fiches et listes de sites : les neuf activités connues (trois
  /// historiques, six autres), et tout autre texte devient [unknown] (jamais une activité
  /// agricole) au lieu de faire échouer le site.
  static Activity fromJsonOrUnknown(String value) => switch (value) {
    'construction' => Activity.construction,
    'lodging' => Activity.lodging,
    'rental' => Activity.rental,
    'event' => Activity.event,
    'catering' => Activity.catering,
    'leisure' => Activity.leisure,
    'crops' || 'poultry' || 'pigs' => fromJson(value),
    _ => Activity.unknown,
  };

  /// Lit une liste d'activités sans doublon, dans l'ordre reçu ; les textes inconnus sont
  /// regroupés en une seule [unknown]. Une valeur qui n'est pas un texte reste une erreur de format.
  static List<Activity> listFromJson(List<dynamic> values) {
    final activities = <Activity>[];
    for (final value in values.cast<String>()) {
      final activity = fromJsonOrUnknown(value);
      if (!activities.contains(activity)) activities.add(activity);
    }
    return List.unmodifiable(activities);
  }
}

/// Nature d'un site, absente des réponses historiques (alors `null`, jamais « agricole » par défaut).
/// Aucun type n'implique un droit, un accès à un domaine ou un comportement métier.
enum SiteType {
  agricultural('Ferme agricole'),
  lodging('Hébergement'),
  residential('Immobilier résidentiel'),
  mixed('Site mixte'),
  unknown('Type de site non reconnu');

  const SiteType(this.label);
  final String label;

  /// Absent ou `null` : pas de type ; texte inconnu : [unknown] ; jamais [agricultural] par défaut.
  static SiteType? fromJsonOrNull(String? value) => switch (value) {
    null => null,
    'agricultural' => SiteType.agricultural,
    'lodging' => SiteType.lodging,
    'residential' => SiteType.residential,
    'mixed' => SiteType.mixed,
    _ => SiteType.unknown,
  };
}

/// Rôle local à une ferme, tel que renvoyé par l'API : anciennes valeurs
/// (`manager`, `worker`, `viewer`) et valeurs actuelles (`admin`, `manager`,
/// `employee`) restent distinctes. Aucune valeur n'est rapprochée d'une autre ;
/// l'affichage d'un rôle ne donne aucun droit. Seul `manager` ouvre la garde
/// existante `MyFarm.isManager` ; `unknown` n'accorde aucune capacité.
enum FarmRole {
  admin('Administrateur'),
  manager('Responsable'),
  employee('Employé'),
  worker('Équipe'),
  viewer('Lecture'),
  unknown('Rôle non reconnu');

  const FarmRole(this.label);
  final String label;

  /// Lit un rôle de façon stricte : une valeur inconnue lève une [FormatException].
  static FarmRole fromJson(String value) => switch (value) {
    'admin' => FarmRole.admin,
    'manager' => FarmRole.manager,
    'employee' => FarmRole.employee,
    'worker' => FarmRole.worker,
    'viewer' => FarmRole.viewer,
    _ => throw FormatException('Rôle de ferme inconnu : $value'),
  };

  /// Lit une liste de rôles sans qu'une valeur inconnue fasse échouer l'ensemble :
  /// elle devient [FarmRole.unknown] (sans capacité), affichée une seule fois.
  static List<FarmRole> listFromJson(List<dynamic> values) {
    final roles = <FarmRole>[];
    for (final value in values.cast<String>()) {
      final role = switch (value) {
        'admin' || 'manager' || 'employee' || 'worker' || 'viewer' => fromJson(value),
        _ => FarmRole.unknown,
      };
      if (!roles.contains(role)) roles.add(role);
    }
    return List.unmodifiable(roles);
  }
}

enum FinanceAccess {
  none('Aucun accès financier'),
  view('Finances en lecture'),
  manage('Finances en gestion');

  const FinanceAccess(this.label);
  final String label;

  static FinanceAccess fromJson(String value) => switch (value) {
    'none' => FinanceAccess.none,
    'view' => FinanceAccess.view,
    'manage' => FinanceAccess.manage,
    _ => throw FormatException('Accès financier inconnu : $value'),
  };
}

/// Coordonnées en chaînes décimales exactes ; `isExample` signale un point fictif.
@immutable
class GeoPoint {
  const GeoPoint({required this.latitude, required this.longitude, required this.isExample});

  factory GeoPoint.fromJson(Map<String, dynamic> json) => GeoPoint(
    latitude: json['latitude'] as String,
    longitude: json['longitude'] as String,
    isExample: json['isExample'] as bool,
  );

  final String latitude;
  final String longitude;
  final bool isExample;

  String get label => '${ExactDecimal.display(latitude)}, ${ExactDecimal.display(longitude)}';
}

@immutable
class Farm {
  const Farm({
    required this.id,
    required this.organizationId,
    required this.name,
    required this.region,
    required this.commune,
    required this.location,
    required this.timezone,
    required this.activities,
    required this.isFictitious,
    this.siteType,
  });

  factory Farm.fromJson(Map<String, dynamic> json) => Farm(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    siteType: SiteType.fromJsonOrNull(json['siteType'] as String?),
    name: json['name'] as String,
    region: json['region'] as String,
    commune: json['commune'] as String,
    location: json['location'] == null ? null : GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    timezone: json['timezone'] as String,
    activities: Activity.listFromJson(json['activities'] as List),
    isFictitious: json['isFictitious'] as bool,
  );

  final String id;
  final String organizationId;

  /// Nature du site, `null` pour une réponse historique qui n'en porte pas.
  final SiteType? siteType;
  final String name;
  final String region;
  final String commune;
  final GeoPoint? location;
  final String timezone;

  /// Peut être vide ou ne contenir aucune activité agricole (site d'hébergement, par exemple).
  final List<Activity> activities;
  final bool isFictitious;
}

/// Ferme accessible et droits locaux de l'utilisateur sur elle.
@immutable
class MyFarm {
  const MyFarm({required this.farm, required this.roles, required this.financeAccess, required this.viaOrganization});

  factory MyFarm.fromJson(Map<String, dynamic> json) {
    final access = json['access'] as Map<String, dynamic>;
    return MyFarm(
      farm: Farm.fromJson(json['farm'] as Map<String, dynamic>),
      roles: FarmRole.listFromJson(access['roles'] as List),
      financeAccess: FinanceAccess.fromJson(access['financeAccess'] as String),
      viaOrganization: access['viaOrganization'] as bool,
    );
  }

  final Farm farm;
  final List<FarmRole> roles;
  final FinanceAccess financeAccess;

  /// Accès hérité d'une permission d'entreprise plutôt que d'une affectation.
  final bool viaOrganization;

  /// Garde historique inchangée : ni `admin`, ni `employee`, ni un rôle inconnu n'y équivaut.
  bool get isManager => roles.contains(FarmRole.manager);
}

@immutable
class FarmDirectory {
  const FarmDirectory({required this.farms, required this.canConsolidate});

  factory FarmDirectory.fromJson(Map<String, dynamic> json) => FarmDirectory(
    farms: (json['items'] as List).cast<Map<String, dynamic>>().map(MyFarm.fromJson).toList(growable: false),
    canConsolidate: json['canConsolidate'] as bool,
  );

  final List<MyFarm> farms;

  /// Vue « Toutes les fermes » autorisée (sur les seules fermes accessibles).
  final bool canConsolidate;

  MyFarm? byId(String id) => farms.where((f) => f.farm.id == id).firstOrNull;
}

@immutable
class Land {
  const Land({
    required this.id,
    required this.farmId,
    required this.name,
    required this.surfaceHa,
    required this.uses,
    required this.location,
    required this.plotCount,
    required this.plotsSurfaceHa,
    required this.remainingSurfaceHa,
  });

  factory Land.fromJson(Map<String, dynamic> json) => Land(
    id: json['id'] as String,
    farmId: json['farmId'] as String,
    name: json['name'] as String,
    surfaceHa: json['surfaceHa'] as String,
    uses: (json['uses'] as List).cast<String>(),
    location: json['location'] == null ? null : GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    plotCount: json['plotCount'] as int,
    plotsSurfaceHa: json['plotsSurfaceHa'] as String,
    remainingSurfaceHa: json['remainingSurfaceHa'] as String,
  );

  final String id;
  final String farmId;
  final String name;
  final String surfaceHa;
  final List<String> uses;

  /// Coordonnées propres au terrain (site éloigné), sinon celles de la ferme.
  final GeoPoint? location;
  final int plotCount;
  final String plotsSurfaceHa;
  final String remainingSurfaceHa;
}

@immutable
class FarmMember {
  const FarmMember({
    required this.userId,
    required this.displayName,
    required this.farmRoles,
    required this.financeAccess,
  });

  factory FarmMember.fromJson(Map<String, dynamic> json) => FarmMember(
    userId: json['userId'] as String,
    displayName: json['displayName'] as String,
    farmRoles: FarmRole.listFromJson(json['farmRoles'] as List),
    financeAccess: FinanceAccess.fromJson(json['financeAccess'] as String),
  );

  final String userId;
  final String displayName;
  final List<FarmRole> farmRoles;
  final FinanceAccess financeAccess;
}

@immutable
class ConsolidatedOverview {
  const ConsolidatedOverview({
    required this.includedFarms,
    required this.landSurfaceHa,
    required this.plotSurfaceHa,
    required this.openTaskCount,
    required this.chickens,
    required this.pigs,
  });

  factory ConsolidatedOverview.fromJson(Map<String, dynamic> json) {
    final animals = json['animals'] as Map<String, dynamic>;
    return ConsolidatedOverview(
      includedFarms: [
        for (final f in (json['includedFarms'] as List).cast<Map<String, dynamic>>()) f['name'] as String,
      ],
      landSurfaceHa: json['landSurfaceHa'] as String,
      plotSurfaceHa: json['plotSurfaceHa'] as String,
      openTaskCount: json['openTaskCount'] as int,
      chickens: animals['chicken'] as int,
      pigs: animals['pig'] as int,
    );
  }

  final List<String> includedFarms;
  final String landSurfaceHa;
  final String plotSurfaceHa;
  final int openTaskCount;
  final int chickens;
  final int pigs;
}
