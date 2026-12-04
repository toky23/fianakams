import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:flutter_test/flutter_test.dart';

const _farmId = '00000000-0000-4000-8000-000000000a01';
const _orgId = '00000000-0000-4000-8000-000000000b01';

/// Réponse fictive de l'API ; aucune donnée réelle.
Map<String, dynamic> _item({
  String id = _farmId,
  required List<String> roles,
  String financeAccess = 'none',
  bool viaOrganization = false,
}) => {
  'farm': {
    'id': id,
    'organizationId': _orgId,
    'name': 'Ferme fictive $id',
    'region': 'Analamanga',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': 'Indian/Antananarivo',
    'activities': ['crops'],
    'isFictitious': true,
  },
  'access': {'roles': roles, 'financeAccess': financeAccess, 'viaOrganization': viaOrganization},
};

MyFarm _farm(List<String> roles, {String financeAccess = 'none', bool viaOrganization = false}) =>
    MyFarm.fromJson(_item(roles: roles, financeAccess: financeAccess, viaOrganization: viaOrganization));

void main() {
  group('rôles de ferme : valeurs anciennes et actuelles', () {
    test('lit les cinq valeurs sans les confondre, avec un libellé distinct', () {
      expect(FarmRole.fromJson('admin'), FarmRole.admin);
      expect(FarmRole.fromJson('manager'), FarmRole.manager);
      expect(FarmRole.fromJson('employee'), FarmRole.employee);
      expect(FarmRole.fromJson('worker'), FarmRole.worker);
      expect(FarmRole.fromJson('viewer'), FarmRole.viewer);

      final labels = [
        FarmRole.admin,
        FarmRole.manager,
        FarmRole.employee,
        FarmRole.worker,
        FarmRole.viewer,
        FarmRole.unknown,
      ].map((r) => r.label);
      expect(labels.toSet().length, 6);
      // Libellés historiques conservés.
      expect(FarmRole.manager.label, 'Responsable');
      expect(FarmRole.worker.label, 'Équipe');
      expect(FarmRole.viewer.label, 'Lecture');
    });

    test('anciennes valeurs d’un accès (manager, worker, viewer)', () {
      final farm = _farm(['manager', 'worker', 'viewer']);
      expect(farm.roles, [FarmRole.manager, FarmRole.worker, FarmRole.viewer]);
      expect(farm.isManager, isTrue);
    });

    test('valeurs actuelles d’un accès (admin, employee)', () {
      final farm = _farm(['admin', 'employee']);
      expect(farm.roles, [FarmRole.admin, FarmRole.employee]);
      expect(farm.isManager, isFalse);
    });

    test('combinaison de valeurs anciennes et actuelles, ordre conservé', () {
      final farm = _farm(['employee', 'manager', 'viewer', 'admin']);
      expect(farm.roles, [FarmRole.employee, FarmRole.manager, FarmRole.viewer, FarmRole.admin]);
      expect(farm.isManager, isTrue, reason: 'manager explicite');
    });

    test('la lecture stricte d’une valeur seule refuse toujours une valeur inconnue', () {
      expect(() => FarmRole.fromJson('owner'), throwsFormatException);
    });
  });

  group('absence d’élévation', () {
    test('viewer reste viewer : ni employé, ni responsable', () {
      final farm = _farm(['viewer']);
      expect(farm.roles, [FarmRole.viewer]);
      expect(farm.roles, isNot(contains(FarmRole.employee)));
      expect(farm.isManager, isFalse);
    });

    test('worker reste worker et n’est pas rapproché d’employee', () {
      final farm = _farm(['worker']);
      expect(farm.roles, [FarmRole.worker]);
      expect(farm.roles, isNot(contains(FarmRole.employee)));
      expect(farm.isManager, isFalse);
    });

    test('admin n’équivaut pas à manager dans la garde existante', () {
      final farm = _farm(['admin'], financeAccess: 'manage');
      expect(farm.roles, [FarmRole.admin]);
      expect(farm.isManager, isFalse);
    });

    test('employee n’équivaut pas à manager', () {
      expect(_farm(['employee']).isManager, isFalse);
    });

    test('seul manager ouvre isManager, parmi toutes les valeurs reconnues', () {
      for (final value in ['admin', 'employee', 'worker', 'viewer', 'inconnu']) {
        expect(_farm([value]).isManager, isFalse, reason: value);
      }
      expect(_farm(['manager']).isManager, isTrue);
    });

    test('un accès via l’entreprise ne change aucun rôle lu', () {
      final farm = _farm(['viewer'], viaOrganization: true);
      expect(farm.viaOrganization, isTrue);
      expect(farm.roles, [FarmRole.viewer]);
      expect(farm.isManager, isFalse);
    });
  });

  group('rôle inconnu', () {
    test('devient « Rôle non reconnu » sans capacité', () {
      final farm = _farm(['superuser']);
      expect(farm.roles, [FarmRole.unknown]);
      expect(farm.roles.single.label, 'Rôle non reconnu');
      expect(farm.isManager, isFalse);
    });

    test('plusieurs inconnus sont affichés une seule fois, les valeurs connues sont conservées', () {
      final farm = _farm(['owner', 'viewer', 'superuser']);
      expect(farm.roles, [FarmRole.unknown, FarmRole.viewer]);
      expect(farm.isManager, isFalse);
    });

    test('un inconnu n’efface ni n’ajoute le rôle manager', () {
      expect(_farm(['owner', 'manager']).isManager, isTrue);
      expect(_farm(['owner', 'employee']).isManager, isFalse);
    });

    test('la liste des fermes n’est pas cassée par un rôle inconnu', () {
      final directory = FarmDirectory.fromJson({
        'items': [
          _item(id: '00000000-0000-4000-8000-000000000a01', roles: ['manager']),
          _item(id: '00000000-0000-4000-8000-000000000a02', roles: ['futur_role']),
          _item(id: '00000000-0000-4000-8000-000000000a03', roles: ['admin']),
          _item(id: '00000000-0000-4000-8000-000000000a04', roles: ['viewer']),
        ],
        'canConsolidate': false,
      });
      expect(directory.farms.length, 4);
      expect(directory.farms.map((f) => f.isManager), [true, false, false, false]);
      expect(directory.byId('00000000-0000-4000-8000-000000000a02')!.roles, [FarmRole.unknown]);
    });

    test('un type invalide (non-chaîne) reste une erreur de format, pas un rôle', () {
      final json = _item(roles: const []);
      (json['access'] as Map<String, dynamic>)['roles'] = [1];
      expect(() => MyFarm.fromJson(json), throwsA(isA<TypeError>()));
    });
  });

  group('organisation et finance indépendantes', () {
    test('financeAccess ne dépend pas des rôles lus', () {
      for (final role in ['admin', 'manager', 'employee', 'worker', 'viewer', 'inconnu']) {
        for (final finance in ['none', 'view', 'manage']) {
          final farm = _farm([role], financeAccess: finance);
          expect(farm.financeAccess, FinanceAccess.fromJson(finance), reason: '$role / $finance');
        }
      }
    });

    test('un rôle élevé n’accorde aucune finance, un rôle limité n’en retire aucune', () {
      expect(_farm(['admin', 'manager']).financeAccess, FinanceAccess.none);
      expect(_farm(['viewer'], financeAccess: 'manage').financeAccess, FinanceAccess.manage);
      expect(_farm(['employee'], financeAccess: 'view').financeAccess, FinanceAccess.view);
      expect(_farm(['futur_role'], financeAccess: 'manage').financeAccess, FinanceAccess.manage);
    });

    test('viaOrganization est indépendant des rôles et de la finance', () {
      final inherited = _farm(['employee'], financeAccess: 'none', viaOrganization: true);
      expect(inherited.viaOrganization, isTrue);
      expect(inherited.financeAccess, FinanceAccess.none);
      expect(inherited.isManager, isFalse);

      final assigned = _farm(['manager'], financeAccess: 'manage');
      expect(assigned.viaOrganization, isFalse);
      expect(assigned.financeAccess, FinanceAccess.manage);
      expect(assigned.isManager, isTrue);
    });

    test('financeAccess inconnu reste refusé (hors périmètre : rôles seulement)', () {
      expect(() => _farm(['viewer'], financeAccess: 'full'), throwsFormatException);
    });
  });

  group('membres d’équipe', () {
    FarmMember member(List<String> roles, String finance) => FarmMember.fromJson({
      'assignmentId': '00000000-0000-4000-8000-000000000c01',
      'userId': '00000000-0000-4000-8000-000000000d01',
      'displayName': 'Personne fictive',
      'organizationRoles': ['employee'],
      'farmRoles': roles,
      'financeAccess': finance,
    });

    test('lit anciennes, actuelles et inconnues sans élévation', () {
      final m = member(['admin', 'worker', 'viewer', 'employee', 'futur_role'], 'view');
      expect(m.farmRoles, [FarmRole.admin, FarmRole.worker, FarmRole.viewer, FarmRole.employee, FarmRole.unknown]);
      expect(m.financeAccess, FinanceAccess.view);
    });

    test('la finance d’un membre reste indépendante de ses rôles', () {
      expect(member(['admin'], 'none').financeAccess, FinanceAccess.none);
      expect(member(['viewer'], 'manage').financeAccess, FinanceAccess.manage);
    });
  });
}
