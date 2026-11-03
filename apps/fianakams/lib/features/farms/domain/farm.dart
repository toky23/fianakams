import 'package:flutter/foundation.dart';

import '../../../core/domain/decimal.dart';

enum Activity {
  crops('Cultures'),
  poultry('Poules pondeuses'),
  pigs('Porcs');

  const Activity(this.label);
  final String label;

  static Activity fromJson(String value) => switch (value) {
    'crops' => Activity.crops,
    'poultry' => Activity.poultry,
    'pigs' => Activity.pigs,
    _ => throw FormatException('Activité inconnue : $value'),
  };
}

enum FarmRole {
  manager('Responsable'),
  worker('Équipe'),
  viewer('Lecture');

  const FarmRole(this.label);
  final String label;

  static FarmRole fromJson(String value) => switch (value) {
    'manager' => FarmRole.manager,
    'worker' => FarmRole.worker,
    'viewer' => FarmRole.viewer,
    _ => throw FormatException('Rôle de ferme inconnu : $value'),
  };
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
  });

  factory Farm.fromJson(Map<String, dynamic> json) => Farm(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    name: json['name'] as String,
    region: json['region'] as String,
    commune: json['commune'] as String,
    location: json['location'] == null ? null : GeoPoint.fromJson(json['location'] as Map<String, dynamic>),
    timezone: json['timezone'] as String,
    activities: (json['activities'] as List).cast<String>().map(Activity.fromJson).toList(growable: false),
    isFictitious: json['isFictitious'] as bool,
  );

  final String id;
  final String organizationId;
  final String name;
  final String region;
  final String commune;
  final GeoPoint? location;
  final String timezone;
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
      roles: (access['roles'] as List).cast<String>().map(FarmRole.fromJson).toList(growable: false),
      financeAccess: FinanceAccess.fromJson(access['financeAccess'] as String),
      viaOrganization: access['viaOrganization'] as bool,
    );
  }

  final Farm farm;
  final List<FarmRole> roles;
  final FinanceAccess financeAccess;

  /// Accès hérité d'une permission d'entreprise plutôt que d'une affectation.
  final bool viaOrganization;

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
    farmRoles: (json['farmRoles'] as List).cast<String>().map(FarmRole.fromJson).toList(growable: false),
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
