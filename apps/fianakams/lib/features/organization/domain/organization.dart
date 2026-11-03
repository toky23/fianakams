import 'package:flutter/foundation.dart';

enum Role {
  admin('Administrateur'),
  familyMember('Membre familial'),
  operationsManager('Responsable d’exploitation'),
  employee('Employé');

  const Role(this.label);
  final String label;

  static Role fromJson(String value) => switch (value) {
    'admin' => Role.admin,
    'family_member' => Role.familyMember,
    'operations_manager' => Role.operationsManager,
    'employee' => Role.employee,
    _ => throw FormatException('Rôle inconnu : $value'),
  };
}

@immutable
class Organization {
  const Organization({
    required this.id,
    required this.name,
    required this.currencyCode,
    required this.currencyDecimals,
    required this.timezone,
    required this.isFictitious,
  });

  factory Organization.fromJson(Map<String, dynamic> json) => Organization(
    id: json['id'] as String,
    name: json['name'] as String,
    currencyCode: json['currencyCode'] as String,
    currencyDecimals: json['currencyDecimals'] as int,
    timezone: json['timezone'] as String,
    isFictitious: json['isFictitious'] as bool,
  );

  final String id;
  final String name;
  final String currencyCode;
  final int currencyDecimals;
  final String timezone;
  final bool isFictitious;
}

/// Permissions d'entreprise, distinctes des rôles et des affectations par ferme.
abstract final class OrganizationPermission {
  static const farmsAll = 'farms.all';
  static const farmsConsolidated = 'farms.consolidated';
  static const financeOrganization = 'finance.organization';
  static const acquisitionRead = 'acquisition.read';
  static const acquisitionCentral = 'acquisition.central';
  static const acquisitionFinanceRead = 'acquisition.finance.read';
  static const acquisitionDocumentsRead = 'acquisition.documents.read';
}

@immutable
class MyOrganization {
  const MyOrganization({required this.organization, required this.roles, this.permissions = const {}});

  factory MyOrganization.fromJson(Map<String, dynamic> json) => MyOrganization(
    organization: Organization.fromJson(json['organization'] as Map<String, dynamic>),
    roles: (json['roles'] as List).cast<String>().map(Role.fromJson).toList(growable: false),
    permissions: ((json['permissions'] as List?) ?? const []).cast<String>().toSet(),
  );

  final Organization organization;
  final List<Role> roles;
  final Set<String> permissions;

  bool can(String permission) => permissions.contains(permission);
}
