import '../domain/decimal.dart';
import '../domain/local_time.dart';
import '../errors/app_failure.dart';
import 'fixture_data.dart';
import 'local_acquisitions.dart';
import 'local_recurrence_preview.dart';
import 'local_weather.dart';

typedef Json = Map<String, dynamic>;

/// Accès d'un membre à une ferme, comme `resolveAccessibleFarms` côté serveur.
class LocalFarmAccess {
  const LocalFarmAccess(this.farm, this.roles, this.financeAccess, {required this.viaOrganization});
  final Json farm;
  final List<String> roles;
  final String financeAccess;
  final bool viaOrganization;

  String get id => farm['id'] as String;

  Json toJson() => {
    'farm': farm,
    'access': {'roles': roles, 'financeAccess': financeAccess, 'viaOrganization': viaOrganization},
  };
}

/// Portage local des routes de lecture du backend (`backend/src/modules`) sur le
/// jeu fictif : mêmes réponses JSON, mêmes refus (404 uniforme, 403 sur action
/// refusée dans une ferme accessible). Les tests de parité le comparent au contrat.
class LocalBackend {
  LocalBackend(this.data, {required this.userId, required this.now, this.weatherFailure = false});

  final FixtureData data;
  final String userId;
  final DateTime now;
  final bool weatherFailure;

  static final _uuid = RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
  static const _openTaskStatuses = {'todo', 'in_progress', 'submitted'};

  late final List<_Route> _routes = [
    _Route(r'/v1/me/organizations', (_, _) => _myOrganizations()),
    _Route(r'/v1/organizations/([^/]+)/farms', (p, _) => _farms(p[0])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)', (p, _) => _farmAccess(p[0], p[1]).toJson()),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/lands', (p, _) => _lands(p[0], p[1])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/members', (p, _) => _members(p[0], p[1])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/plots/([^/]+)/cycles', (p, _) => _plotCycles(p[0], p[1], p[2])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/plots', (p, _) => _farmList('plots', p[0], p[1])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/animal-batches', (p, _) => _farmList('animalBatches', p[0], p[1])),
    _Route(
      r'/v1/organizations/([^/]+)/farms/([^/]+)/tasks/recurrence-preview',
      (p, q) => _taskRecurrencePreview(p[0], p[1], q),
    ),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/tasks', (p, _) => _tasks(p[0], p[1])),
    _Route(r'/v1/organizations/([^/]+)/farms/([^/]+)/weather', (p, q) => _weather(p[0], p[1], q)),
    _Route(r'/v1/organizations/([^/]+)/consolidated/overview', (p, _) => _overview(p[0])),
    _Route(r'/v1/organizations/([^/]+)/notifications', (p, _) => _notifications(p[0])),
    _Route(r'/v1/organizations/([^/]+)/land-acquisitions', (p, q) => _acquisitions(p[0], q)),
    _Route(r'/v1/organizations/([^/]+)/land-acquisitions/([^/]+)', (p, _) => _acquisition(p[0], p[1])),
    _Route(
      r'/v1/organizations/([^/]+)/land-acquisitions/([^/]+)/financial-summary',
      (p, _) => _acquisitionFinance(p[0], p[1]),
    ),
  ];

  Json get(String path, {Map<String, String> query = const {}}) {
    for (final route in _routes) {
      final match = route.pattern.firstMatch(path);
      if (match == null) continue;
      final params = [for (var i = 1; i <= match.groupCount; i++) match.group(i)!];
      for (final id in params) {
        if (!_uuid.hasMatch(id)) {
          throw const ValidationFailure(
            fieldErrors: {
              'id': ['Identifiant invalide.'],
            },
          );
        }
      }
      return route.handler(params, query);
    }
    throw const NotFoundFailure();
  }

  // ---- Entreprise et fermes ----

  Json _membership(String organizationId) {
    final membership = data
        .list('memberships')
        .where((m) => m['userId'] == userId && m['organizationId'] == organizationId && m['status'] == 'active')
        .firstOrNull;
    if (membership == null) throw const NotFoundFailure();
    return membership;
  }

  List<String> _permissions(Json membership) => (membership['permissions'] as List).cast<String>();

  List<LocalFarmAccess> accessibleFarms(Json membership) {
    final organizationId = membership['organizationId'];
    final farms =
        data.list('farms').where((f) => f['organizationId'] == organizationId && f['status'] == 'active').toList()
          ..sort(_byNameThenId);
    final permissions = _permissions(membership);
    if (permissions.contains('farms.all')) {
      final finance = permissions.contains('finance.organization') ? 'manage' : 'none';
      return [
        for (final f in farms) LocalFarmAccess(f, const ['manager'], finance, viaOrganization: true),
      ];
    }
    final assignments = data
        .list('farmAssignments')
        .where((a) => a['membershipId'] == membership['id'] && a['status'] == 'active');
    return [
      for (final farm in farms)
        for (final a in assignments.where((a) => a['farmId'] == farm['id']).take(1))
          LocalFarmAccess(
            farm,
            (a['roles'] as List).cast<String>(),
            a['financeAccess'] as String,
            viaOrganization: false,
          ),
    ];
  }

  LocalFarmAccess _farmAccess(String organizationId, String farmId) {
    final access = accessibleFarms(_membership(organizationId)).where((a) => a.id == farmId).firstOrNull;
    if (access == null) throw const NotFoundFailure();
    return access;
  }

  Json _myOrganizations() {
    final organizations = {for (final o in data.list('organizations')) o['id']: o};
    return _page([
      for (final m in data.list('memberships'))
        if (m['userId'] == userId && m['status'] == 'active')
          {'organization': organizations[m['organizationId']], 'roles': m['roles'], 'permissions': m['permissions']},
    ]);
  }

  Json _farms(String organizationId) {
    final membership = _membership(organizationId);
    return {
      'items': [for (final a in accessibleFarms(membership)) a.toJson()],
      'canConsolidate': _permissions(membership).contains('farms.consolidated'),
    };
  }

  List<Json> _inFarm(String key, String organizationId, String farmId) =>
      data.list(key).where((x) => x['organizationId'] == organizationId && x['farmId'] == farmId).toList();

  Json _farmList(String key, String organizationId, String farmId) {
    _farmAccess(organizationId, farmId);
    return _page(_inFarm(key, organizationId, farmId)..sort(_byNameThenId));
  }

  Json _tasks(String organizationId, String farmId) {
    _farmAccess(organizationId, farmId);
    return _page(_sortedTasks(organizationId, farmId));
  }

  Json _taskRecurrencePreview(String organizationId, String farmId, Map<String, String> query) {
    final access = _farmAccess(organizationId, farmId);
    if (!access.roles.contains('manager')) throw const PermissionFailure();
    return LocalRecurrencePreview.build(farm: access.farm, now: now, query: query);
  }

  List<Json> _sortedTasks(String organizationId, String farmId) =>
      _inFarm('tasks', organizationId, farmId)..sort((a, b) {
        final byDate = (a['localDate'] as String).compareTo(b['localDate'] as String);
        return byDate != 0 ? byDate : (a['id'] as String).compareTo(b['id'] as String);
      });

  Json _lands(String organizationId, String farmId) {
    _farmAccess(organizationId, farmId);
    final plots = _inFarm('plots', organizationId, farmId).where((p) => p['status'] == 'active');
    final lands = _inFarm('lands', organizationId, farmId)..sort(_byNameThenId);
    return _page([
      for (final land in lands)
        () {
          final surfaces = [
            for (final p in plots)
              if (p['landId'] == land['id']) p['surfaceHa'] as String,
          ];
          final used = ExactDecimal.sum(surfaces);
          return {
            ...land,
            'plotCount': surfaces.length,
            'plotsSurfaceHa': ExactDecimal.format(used),
            'remainingSurfaceHa': ExactDecimal.format(ExactDecimal.parse(land['surfaceHa'] as String) - used),
          };
        }(),
    ]);
  }

  Json _plotCycles(String organizationId, String farmId, String plotId) {
    _farmAccess(organizationId, farmId);
    final plotExists = _inFarm('plots', organizationId, farmId).any((p) => p['id'] == plotId);
    if (!plotExists) throw const NotFoundFailure();
    final cycles =
        [
          for (final c in _inFarm('cropCycles', organizationId, farmId))
            if (c['plotId'] == plotId) {...c, 'actualEndDate': c['actualEndDate']},
        ]..sort((a, b) {
          if (a['status'] == 'active' && b['status'] != 'active') return -1;
          if (b['status'] == 'active' && a['status'] != 'active') return 1;
          final aStart = (a['actualStartDate'] ?? a['plannedStartDate']) as String;
          final bStart = (b['actualStartDate'] ?? b['plannedStartDate']) as String;
          return bStart.compareTo(aStart);
        });
    return _page(cycles);
  }

  Json _members(String organizationId, String farmId) {
    final access = _farmAccess(organizationId, farmId);
    if (!access.roles.contains('manager')) throw const PermissionFailure();
    final memberships = {for (final m in data.list('memberships')) m['id']: m};
    final users = {for (final u in data.list('users')) u['id']: u};
    return _page([
      for (final a in _inFarm('farmAssignments', organizationId, farmId))
        if (a['status'] == 'active' && memberships[a['membershipId']]?['status'] == 'active')
          {
            'assignmentId': a['id'],
            'userId': memberships[a['membershipId']]!['userId'],
            'displayName': users[memberships[a['membershipId']]!['userId']]!['displayName'],
            'organizationRoles': memberships[a['membershipId']]!['roles'],
            'farmRoles': a['roles'],
            'financeAccess': a['financeAccess'],
          },
    ]);
  }

  Json _overview(String organizationId) {
    final membership = _membership(organizationId);
    if (!_permissions(membership).contains('farms.consolidated')) throw const PermissionFailure();
    final included = accessibleFarms(membership);
    final landSurfaces = <String>[];
    final plotSurfaces = <String>[];
    var openTasks = 0;
    final animals = {'chicken': 0, 'pig': 0};
    for (final farm in included) {
      Iterable<Json> active(String key) => _inFarm(key, organizationId, farm.id).where((x) => x['status'] == 'active');
      landSurfaces.addAll(active('lands').map((l) => l['surfaceHa'] as String));
      plotSurfaces.addAll(active('plots').map((p) => p['surfaceHa'] as String));
      openTasks += _inFarm(
        'tasks',
        organizationId,
        farm.id,
      ).where((t) => _openTaskStatuses.contains(t['status'])).length;
      for (final b in active('animalBatches')) {
        animals[b['species'] as String] = animals[b['species']]! + (b['currentCount'] as int);
      }
    }
    return {
      'includedFarms': [
        for (final f in included) {'id': f.id, 'name': f.farm['name']},
      ],
      'landSurfaceHa': ExactDecimal.sumFormatted(landSurfaces),
      'plotSurfaceHa': ExactDecimal.sumFormatted(plotSurfaces),
      'openTaskCount': openTasks,
      'animals': animals,
    };
  }

  Json _notifications(String organizationId) {
    final farmIds = accessibleFarms(_membership(organizationId)).map((a) => a.id).toSet();
    final items =
        data
            .list('notifications')
            .where((n) => n['organizationId'] == organizationId && n['recipientUserId'] == userId)
            .where((n) => n['farmId'] == null || farmIds.contains(n['farmId']))
            .toList()
          ..sort((a, b) {
            final byDate = (b['createdAt'] as String).compareTo(a['createdAt'] as String);
            return byDate != 0 ? byDate : (a['id'] as String).compareTo(b['id'] as String);
          });
    return _page(items);
  }

  // ---- Météo ----

  Json _weather(String organizationId, String farmId, Map<String, String> query) {
    final farm = _farmAccess(organizationId, farmId).farm;
    final landId = query['landId'];
    Json? land;
    if (landId != null) {
      if (!_uuid.hasMatch(landId)) {
        throw const ValidationFailure(
          fieldErrors: {
            'landId': ['Identifiant invalide.'],
          },
        );
      }
      land = _inFarm('lands', organizationId, farmId).where((l) => l['id'] == landId).firstOrNull;
      if (land == null) throw const NotFoundFailure();
    }
    final point = (land?['location'] ?? farm['location']) as Json?;
    final base = {
      'farmId': farmId,
      'landId': land?['id'],
      'location': point == null
          ? null
          : {
              'latitude': point['latitude'],
              'longitude': point['longitude'],
              'isExample': point['isExample'],
              'source': land?['location'] != null ? 'land' : 'farm',
            },
      'evaluatedAt': now.toUtc().toIso8601String(),
    };
    Json unavailable(String availability, String message) => {
      ...base,
      'availability': availability,
      'freshness': null,
      'message': message,
      'snapshot': null,
      'suggestions': <Json>[],
    };
    if (point == null) return unavailable('no_coordinates', 'Aucune coordonnée n’est renseignée pour ce site.');
    if (weatherFailure) {
      return unavailable('provider_error', 'Le fournisseur météo n’a pas répondu (panne simulée).');
    }
    final entry = data
        .list('weatherDemo')
        .where((e) => e['farmId'] == farmId && e['landId'] == land?['id'])
        .firstOrNull;
    if (entry == null) return unavailable('coverage_insufficient', 'Aucune donnée de démonstration pour ce site.');

    final snapshot = materializeDemoSnapshot(
      entry,
      latitude: point['latitude'] as String,
      longitude: point['longitude'] as String,
      timezone: farm['timezone'] as String,
      now: now,
    );
    return {
      ...base,
      'availability': 'available',
      'freshness': weatherFreshnessAt(snapshot, now),
      'message': null,
      'snapshot': snapshot,
      'suggestions': evaluateWeatherRules(
        farmId: farmId,
        rules: _inFarm('weatherRules', organizationId, farmId),
        snapshot: snapshot,
        tasks: _sortedTasks(organizationId, farmId),
        now: now,
      ),
    };
  }

  // ---- Acquisitions foncières ----

  ({Json membership, AcquisitionRights rights, Map<String, String> farmNames, List<Json> items, String today})
  _visibleAcquisitions(String organizationId) {
    final membership = _membership(organizationId);
    final rights = AcquisitionRights.of(_permissions(membership));
    final farmNames = {for (final a in accessibleFarms(membership)) a.id: a.farm['name'] as String};
    final items = data
        .list('landAcquisitions')
        .where((a) => a['organizationId'] == organizationId)
        .where((a) => canSeeAcquisition(rights, farmNames.keys.toSet(), a))
        .toList();
    final organization = data.list('organizations').firstWhere((o) => o['id'] == organizationId);
    return (
      membership: membership,
      rights: rights,
      farmNames: farmNames,
      items: items,
      today: localDateIn(organization['timezone'] as String, now),
    );
  }

  List<Json> _of(String key, String acquisitionId) =>
      data.list(key).where((x) => x['acquisitionId'] == acquisitionId).toList();

  Json _finances(String organizationId, String acquisitionId) {
    final documents = data
        .list('financeDocuments')
        .where((d) => d['organizationId'] == organizationId && d['acquisitionId'] == acquisitionId)
        .toList();
    final documentIds = documents.map((d) => d['id']).toSet();
    final settlements = data.list('settlements').where((s) => documentIds.contains(s['documentId'])).toList();
    final settlementIds = settlements.map((s) => s['id']).toSet();
    return summarizeAcquisitionFinances(
      agreements: _of('acquisitionAgreements', acquisitionId),
      documents: documents,
      settlements: settlements,
      reimbursements: data
          .list('advanceReimbursements')
          .where((r) => settlementIds.contains(r['settlementId']))
          .toList(),
      budgets: _of('acquisitionBudgets', acquisitionId),
    );
  }

  Json _acquisitionSummary(Json a, Map<String, String> farmNames) => {
    'id': a['id'],
    'reference': a['reference'],
    'name': a['name'],
    'region': a['region'],
    'commune': a['commune'],
    'destinationFarm': a['destinationFarmId'] == null
        ? null
        : {'id': a['destinationFarmId'], 'name': farmNames[a['destinationFarmId']]},
    'accessScope': a['accessScope'],
    'landId': a['landId'],
    'status': a['status'],
    'responsibleUserId': a['responsibleUserId'],
    'operationalAvailability': (a['operationalAvailability'] as Json)['status'],
    'announcedSurfaceHa': a['announcedSurfaceHa'],
    'measuredSurfaceHa': a['measuredSurfaceHa'],
    'isFictitious': a['isFictitious'],
  };

  static const _acquisitionStatuses = {
    'prospection',
    'study',
    'acquisition',
    'procedures',
    'closed',
    'suspended',
    'abandoned',
  };

  Json _acquisitions(String organizationId, Map<String, String> query) {
    final destination = query['destination'];
    final status = query['status'];
    final responsible = query['responsibleUserId'];
    final dueBefore = query['dueBefore'];
    final invalid = <String, List<String>>{
      if (destination != null && destination != 'none' && !_uuid.hasMatch(destination))
        'destination': ['Ferme ou « none » attendu.'],
      if (status != null && !_acquisitionStatuses.contains(status)) 'status': ['État inconnu.'],
      if (responsible != null && !_uuid.hasMatch(responsible)) 'responsibleUserId': ['Identifiant invalide.'],
      if (dueBefore != null && !RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(dueBefore)) 'dueBefore': ['Date invalide.'],
    };
    if (invalid.isNotEmpty) throw ValidationFailure(fieldErrors: invalid);

    final context = _visibleAcquisitions(organizationId);
    final rows = [
      for (final a in context.items)
        if ((status == null || a['status'] == status) &&
            (responsible == null || a['responsibleUserId'] == responsible) &&
            (destination == null ||
                (destination == 'none' ? a['destinationFarmId'] == null : a['destinationFarmId'] == destination)))
          {
            ..._acquisitionSummary(a, context.farmNames),
            'progress': summarizeProgress(_of('acquisitionSteps', a['id'] as String), context.today),
            'sellerPayment': context.rights.financeRead ? _finances(organizationId, a['id'] as String)['seller'] : null,
          },
    ];
    final filtered = rows.where((r) {
      final next = (r['progress'] as Json)['nextDueDate'] as String?;
      return dueBefore == null || (next != null && next.compareTo(dueBefore) <= 0);
    }).toList()..sort((a, b) => (a['reference'] as String).compareTo(b['reference'] as String));
    return _page(filtered);
  }

  ({AcquisitionRights rights, Map<String, String> farmNames, Json acquisition, String today}) _requireAcquisition(
    String organizationId,
    String acquisitionId,
  ) {
    final context = _visibleAcquisitions(organizationId);
    final acquisition = context.items.where((a) => a['id'] == acquisitionId).firstOrNull;
    if (acquisition == null) throw const NotFoundFailure();
    return (rights: context.rights, farmNames: context.farmNames, acquisition: acquisition, today: context.today);
  }

  Json _acquisition(String organizationId, String acquisitionId) {
    final c = _requireAcquisition(organizationId, acquisitionId);
    final a = c.acquisition;
    final steps = _of('acquisitionSteps', acquisitionId)..sort((x, y) => (x['order'] as int) - (y['order'] as int));
    final followUps = _of('acquisitionFollowUps', acquisitionId)
      ..sort((x, y) => (y['date'] as String).compareTo(x['date'] as String));
    final documentsRead = c.rights.documentsRead;
    return {
      ..._acquisitionSummary(a, c.farmNames),
      'announcedSurfaceSource': a['announcedSurfaceSource'],
      'measuredSurfaceSource': a['measuredSurfaceSource'],
      'availabilityDeclaration': a['operationalAvailability'],
      'closure': a['closure'],
      'templateVersion': a['templateVersion'],
      'version': a['version'],
      'progress': summarizeProgress(steps, c.today),
      'steps': steps,
      'followUps': followUps,
      'parties': [
        for (final p in _of('acquisitionParties', acquisitionId))
          {
            'id': p['id'],
            'role': p['role'],
            'displayName': p['displayName'],
            'contact': documentsRead ? p['contact'] : null,
            'contactRestricted': !documentsRead,
          },
      ],
      'documents': [
        for (final d in _of('acquisitionDocuments', acquisitionId))
          {
            'id': d['id'],
            'stepId': d['stepId'],
            'role': d['role'],
            'accessLevel': d['accessLevel'],
            'title': d['accessLevel'] == 'sensitive' && !documentsRead ? null : d['title'],
            'restricted': d['accessLevel'] == 'sensitive' && !documentsRead,
          },
      ],
      'access': {'financeRead': c.rights.financeRead, 'documentsRead': documentsRead, 'manage': c.rights.manage},
    };
  }

  Json _acquisitionFinance(String organizationId, String acquisitionId) {
    final c = _requireAcquisition(organizationId, acquisitionId);
    if (!c.rights.financeRead) throw const PermissionFailure();
    return _finances(organizationId, acquisitionId);
  }

  // ---- Outils ----

  static Json _page(List<Json> items) => {'items': items, 'nextCursor': null};

  static int _byNameThenId(Json a, Json b) {
    final byName = (a['name'] as String).compareTo(b['name'] as String);
    return byName != 0 ? byName : (a['id'] as String).compareTo(b['id'] as String);
  }
}

class _Route {
  _Route(String pattern, this.handler) : pattern = RegExp('^$pattern\$');
  final RegExp pattern;
  final Json Function(List<String> params, Map<String, String> query) handler;
}
