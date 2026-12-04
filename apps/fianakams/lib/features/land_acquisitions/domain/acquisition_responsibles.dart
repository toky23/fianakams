import 'package:flutter/foundation.dart';

/// Responsable proposé dans le filtre. L'identifiant ne sert qu'à la requête : seul le nom,
/// déjà accessible via les droits existants, est affiché.
@immutable
class ResponsibleChoice {
  const ResponsibleChoice({required this.userId, required this.label});
  final String userId;
  final String label;
}

/// Responsables que l'utilisateur peut choisir pour filtrer les dossiers.
///
/// Les noms proviennent uniquement des listes d'équipe déjà lisibles par l'utilisateur
/// (responsable de ferme) ; l'identité courante n'est proposée que si elle est fiable.
/// Un responsable sans nom accessible n'est jamais proposé, ni nommé par déduction.
@immutable
class AcquisitionResponsibles {
  const AcquisitionResponsibles({
    this.currentUserId,
    this.named = const [],
    this.hasUnnamed = false,
    this.hasDossiers = true,
  });

  /// Construit les choix à partir des responsables des dossiers visibles et des noms accessibles.
  factory AcquisitionResponsibles.resolve({
    required String? currentUserId,
    required Iterable<String?> responsibleIds,
    required Map<String, String> accessibleNames,
  }) {
    if (responsibleIds.isEmpty) return const AcquisitionResponsibles(hasDossiers: false);
    final others = {
      for (final id in responsibleIds)
        if (id != null && id != currentUserId) id,
    }.toList()..sort();
    final withName = [
      for (final id in others)
        if (accessibleNames.containsKey(id)) id,
    ];
    final counts = <String, int>{};
    for (final id in withName) {
      counts.update(accessibleNames[id]!, (n) => n + 1, ifAbsent: () => 1);
    }
    final seen = <String, int>{};
    final named = [
      for (final id in withName)
        () {
          final name = accessibleNames[id]!;
          final rank = seen.update(name, (n) => n + 1, ifAbsent: () => 1);
          return ResponsibleChoice(userId: id, label: counts[name]! > 1 ? '$name ($rank)' : name);
        }(),
    ]..sort((a, b) => a.label.compareTo(b.label));
    return AcquisitionResponsibles(
      currentUserId: currentUserId,
      named: named,
      hasUnnamed: others.length > withName.length,
    );
  }

  /// Identité courante si elle est fiable (jamais en mode connecté tant qu'aucune session n'existe).
  final String? currentUserId;

  /// Autres responsables dont le nom est accessible, triés par nom.
  final List<ResponsibleChoice> named;

  /// Des responsables de dossiers visibles ne sont pas proposés faute de nom accessible.
  final bool hasUnnamed;

  /// Aucun dossier visible : il n'y a rien à filtrer, ni limite à signaler.
  final bool hasDossiers;

  bool get canFilter => hasDossiers && (currentUserId != null || named.isNotEmpty);

  /// Explication des limites du filtre ; `null` quand rien n'est masqué.
  String? get limitation {
    if (!hasDossiers) return null;
    final notes = [
      if (!canFilter)
        'Filtre par responsable indisponible : identité du compte non vérifiée et aucun nom de responsable '
            'accessible avec vos droits.'
      else if (currentUserId == null)
        'Identité du compte non vérifiée : « Mes dossiers » n’est pas proposé.',
      if (hasUnnamed) 'Certains responsables ne sont pas proposés : leur nom n’est pas accessible avec votre compte.',
    ];
    return notes.isEmpty ? null : notes.join(' ');
  }
}

/// Choix courant du filtre. L'identifiant d'un autre responsable n'est jamais affiché.
@immutable
class ResponsibleSelection {
  const ResponsibleSelection._(this._mine, this._userId);
  const ResponsibleSelection.member(String userId) : this._(false, userId);

  static const all = ResponsibleSelection._(false, null);
  static const mine = ResponsibleSelection._(true, null);

  final bool _mine;
  final String? _userId;

  bool get isAll => !_mine && _userId == null;
  bool get isMine => _mine;
  bool isMember(String userId) => !_mine && _userId == userId;

  /// Choix réellement applicable : un choix qui n'est plus proposé (changement d'identité,
  /// responsable retiré, identité non vérifiée) revient à « Tous » plutôt qu'à une liste vide.
  ResponsibleSelection effective(AcquisitionResponsibles options) {
    if (_mine) return options.currentUserId == null ? all : this;
    final id = _userId;
    return id != null && options.named.any((c) => c.userId == id) ? this : all;
  }

  /// Identifiant à envoyer au serveur ; `null` sans filtre.
  String? queryUserId(AcquisitionResponsibles options) {
    final applicable = effective(options);
    return applicable._mine ? options.currentUserId : applicable._userId;
  }

  @override
  bool operator ==(Object other) => other is ResponsibleSelection && other._mine == _mine && other._userId == _userId;

  @override
  int get hashCode => Object.hash(_mine, _userId);
}
