import 'package:flutter/foundation.dart';

enum Species {
  chicken('Poules'),
  pig('Porcs');

  const Species(this.label);
  final String label;

  static Species fromJson(String value) => switch (value) {
    'chicken' => Species.chicken,
    'pig' => Species.pig,
    _ => throw FormatException('Espèce inconnue : $value'),
  };
}

@immutable
class AnimalBatch {
  const AnimalBatch({
    required this.id,
    required this.organizationId,
    required this.farmId,
    required this.name,
    required this.species,
    required this.building,
    required this.entryDate,
    required this.initialCount,
    required this.currentCount,
    required this.isClosed,
  });

  factory AnimalBatch.fromJson(Map<String, dynamic> json) => AnimalBatch(
    id: json['id'] as String,
    organizationId: json['organizationId'] as String,
    farmId: json['farmId'] as String,
    name: json['name'] as String,
    species: Species.fromJson(json['species'] as String),
    building: json['building'] as String,
    entryDate: json['entryDate'] as String,
    initialCount: json['initialCount'] as int,
    currentCount: json['currentCount'] as int,
    isClosed: json['status'] == 'closed',
  );

  final String id;
  final String organizationId;
  final String farmId;
  final String name;
  final Species species;
  final String building;

  /// Date métier `YYYY-MM-DD` dans le fuseau de l'exploitation.
  final String entryDate;
  final int initialCount;
  final int currentCount;
  final bool isClosed;
}
