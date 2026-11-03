import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Utilisateur fictif par défaut (`defaultUserId` de `fixtures/demo.json`).
const demoUserId = '00000000-0000-4000-8000-000000000101';

/// En-tête accepté uniquement par le serveur de développement local.
const localUserHeader = 'x-fianakams-local-user';

class DemoIdentity {
  const DemoIdentity(this.userId, this.label, this.description);
  final String userId;
  final String label;
  final String description;
}

/// Profils fictifs permettant d'éprouver les droits par ferme en mode local.
const demoIdentities = [
  DemoIdentity(demoUserId, 'Administratrice', 'Toutes les fermes, finances et dossiers fonciers'),
  DemoIdentity(
    '00000000-0000-4000-8000-000000000102',
    'Membre familial',
    'Lecture Hautes Terres, dossiers fonciers centraux',
  ),
  DemoIdentity(
    '00000000-0000-4000-8000-000000000104',
    'Responsable deux fermes',
    'Hautes Terres et Côte Est, vue consolidée',
  ),
  DemoIdentity(
    '00000000-0000-4000-8000-000000000103',
    'Employé Hautes Terres',
    'Une ferme ; affectation Côte Est révoquée',
  ),
  DemoIdentity('00000000-0000-4000-8000-000000000105', 'Employée Côte Est', 'Une ferme, sans finances'),
];

/// Identité simulée : jamais utilisée en mode connecté, où seule la session compte.
class DemoUserController extends Notifier<String> {
  @override
  String build() => demoUserId;

  void select(String userId) => state = userId;
}

final demoUserProvider = NotifierProvider<DemoUserController, String>(DemoUserController.new);
