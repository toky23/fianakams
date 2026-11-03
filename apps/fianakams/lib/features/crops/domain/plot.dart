import 'package:flutter/foundation.dart';

@immutable
class Plot {
  const Plot({
    required this.id,
    required this.farmId,
    required this.landId,
    required this.name,
    required this.surfaceHa,
    required this.isArchived,
    required this.activeCycleId,
  });

  factory Plot.fromJson(Map<String, dynamic> json) => Plot(
    id: json['id'] as String,
    farmId: json['farmId'] as String,
    landId: json['landId'] as String,
    name: json['name'] as String,
    surfaceHa: json['surfaceHa'] as String,
    isArchived: json['status'] == 'archived',
    activeCycleId: json['activeCycleId'] as String?,
  );

  final String id;
  final String farmId;
  final String landId;
  final String name;

  /// Surface décimale exacte en hectares, conservée en chaîne.
  final String surfaceHa;
  final bool isArchived;
  final String? activeCycleId;
}
