import 'package:flutter/foundation.dart';

enum CropCycleStatus {
  planned('Prévu'),
  active('Actif'),
  closed('Clôturé');

  const CropCycleStatus(this.label);
  final String label;

  static CropCycleStatus parse(String raw) => switch (raw) {
    'planned' => CropCycleStatus.planned,
    'active' => CropCycleStatus.active,
    'closed' => CropCycleStatus.closed,
    _ => throw FormatException('Statut de cycle cultural inconnu : $raw'),
  };
}

@immutable
class CropCycle {
  const CropCycle({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.plotId,
    required this.species,
    required this.variety,
    required this.plannedStartDate,
    required this.actualStartDate,
    required this.plannedEndDate,
    required this.actualEndDate,
    required this.status,
  });

  factory CropCycle.fromJson(Map<String, dynamic> json) => CropCycle(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    farmId: json['farmId'] as String,
    plotId: json['plotId'] as String,
    species: json['species'] as String,
    variety: (json['variety'] as String?) ?? '',
    plannedStartDate: json['plannedStartDate'] as String,
    actualStartDate: json['actualStartDate'] as String?,
    plannedEndDate: json['plannedEndDate'] as String?,
    actualEndDate: json['actualEndDate'] as String?,
    status: CropCycleStatus.parse(json['status'] as String),
  );

  final String id;
  final String organizationId;
  final String farmId;
  final String plotId;
  final String species;
  final String variety;
  final String plannedStartDate;
  final String? actualStartDate;
  final String? plannedEndDate;
  final String? actualEndDate;
  final CropCycleStatus status;

  String get startReferenceDate => actualStartDate ?? plannedStartDate;
}
