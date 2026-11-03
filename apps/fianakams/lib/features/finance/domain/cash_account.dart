import 'package:flutter/foundation.dart';

enum CashAccountType {
  cash('Caisse'),
  bank('Banque'),
  mobileMoney('Mobile money');

  const CashAccountType(this.label);
  final String label;

  static CashAccountType fromJson(String value) => switch (value) {
    'cash' => CashAccountType.cash,
    'bank' => CashAccountType.bank,
    'mobile_money' => CashAccountType.mobileMoney,
    _ => throw FormatException('Type de compte inconnu : $value'),
  };
}

@immutable
class CashAccount {
  const CashAccount({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.name,
    required this.type,
    required this.isArchived,
  });

  factory CashAccount.fromJson(Map<String, dynamic> json) => CashAccount(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    farmId: json['scope'] == 'farm' ? json['farmId'] as String : null,
    name: json['name'] as String,
    type: CashAccountType.fromJson(json['type'] as String),
    isArchived: json['status'] == 'archived',
  );

  final String id;
  final String organizationId;

  /// Ferme propriétaire ; `null` pour un compte partagé de l'entreprise, jamais
  /// réparti automatiquement entre fermes.
  final String? farmId;
  final String name;
  final CashAccountType type;
  final bool isArchived;

  bool get isShared => farmId == null;
}
