import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/domain/task_overdue.dart';
import 'package:fianakams/features/tasks/presentation/task_views.dart';
import 'package:fianakams/features/tasks/presentation/tasks_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Toutes les données de ce fichier sont fictives.

const _orgId = '00000000-0000-4000-8000-000000000b01';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

final _farmMg = _id(101); // fuseau de Madagascar, UTC+3
final _farmUtc = _id(102); // fuseau UTC
final _farmBadZone = _id(103); // fuseau non pris en charge
final _farmEmptyZone = _id(104); // fuseau vide
final _farmOutOfScope = _id(199); // absente du périmètre autorisé

const _mg = 'Indian/Antananarivo';

Map<String, dynamic> _farmEntry(String id, String name, String timezone) => {
  'farm': {
    'id': id,
    'organizationId': _orgId,
    'name': name,
    'region': 'Région fictive',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': timezone,
    'activities': <String>[],
    'isFictitious': true,
  },
  'access': {
    'roles': ['employee'],
    'financeAccess': 'none',
    'viaOrganization': false,
  },
};

Farm _farm(String id, String timezone) =>
    Farm.fromJson(_farmEntry(id, 'Ferme $id', timezone)['farm'] as Map<String, dynamic>);

TaskItem _task(
  int n, {
  String? farmId,
  String title = 'Tâche fictive',
  String localDate = '2026-11-01',
  String status = 'todo',
  String? scheduledTime,
}) => TaskItem.fromJson({
  'id': _id(n),
  'organizationId': _orgId,
  'farmId': farmId ?? _farmMg,
  'activity': null,
  'title': title,
  'assigneeUserId': _id(200),
  'localDate': localDate,
  'priority': 'normal',
  'status': status,
  'scheduledTime': ?scheduledTime,
});

Set<String> _overdue(List<TaskItem> tasks, DateTime now, [List<Farm>? farms]) =>
    overdueTaskIds(tasks: tasks, farms: farms ?? [_farm(_farmMg, _mg), _farm(_farmUtc, 'UTC')], now: now);

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('TaskItem.isOverdueOn', () {
    test('ouverte et strictement antérieure à aujourd’hui : en retard', () {
      for (final status in ['todo', 'in_progress', 'submitted']) {
        expect(
          _task(1, status: status, localDate: '2026-11-01').isOverdueOn('2026-11-02'),
          isTrue,
          reason: status,
        );
      }
      expect(_task(1, localDate: '2025-12-31').isOverdueOn('2026-01-01'), isTrue, reason: 'changement d’année');
      expect(_task(1, localDate: '2024-02-29').isOverdueOn('2024-03-01'), isTrue, reason: 'année bissextile');
    });

    test('le jour même et les dates futures ne sont pas en retard, quelle que soit l’heure prévue', () {
      for (final time in [null, '00:00', '12:00', '23:59']) {
        final task = _task(1, localDate: '2026-11-02', scheduledTime: time);
        expect(task.isOverdueOn('2026-11-02'), isFalse, reason: 'heure $time');
      }
      expect(_task(1, localDate: '2026-11-03').isOverdueOn('2026-11-02'), isFalse);
    });

    test('l’heure prévue n’avance ni ne retarde le retard d’une tâche d’un jour passé', () {
      for (final time in [null, '00:00', '23:59']) {
        expect(_task(1, localDate: '2026-11-01', scheduledTime: time).isOverdueOn('2026-11-02'), isTrue);
      }
    });

    test('terminée ou annulée n’est jamais en retard', () {
      for (final status in ['done', 'cancelled']) {
        expect(
          _task(1, status: status, localDate: '2020-01-01').isOverdueOn('2026-11-02'),
          isFalse,
          reason: status,
        );
      }
    });

    test('date de tâche invalide : jamais en retard', () {
      for (final date in [
        '',
        '2026-1-5',
        '2026-13-01',
        '2026-02-30',
        '2023-02-29',
        '2026-00-10',
        '2026-11-00',
        '0000-01-01',
        '2026-11-01T10:00:00Z',
        ' 2026-11-01',
        '2026-11-01\n',
        '20261101',
        'hier',
        '１２０２-11-01',
      ]) {
        expect(_task(1, localDate: date).isOverdueOn('2026-11-02'), isFalse, reason: 'date « $date »');
      }
    });

    test('date de référence invalide : jamais en retard', () {
      for (final today in ['', '2026-11-2', '2026-02-30', 'aujourd’hui', '2026-11-02T00:00:00Z']) {
        expect(_task(1, localDate: '2026-11-01').isOverdueOn(today), isFalse, reason: 'today « $today »');
      }
    });
  });

  group('overdueTaskIds : date limite et minuit dans le fuseau de la ferme', () {
    final tasks = [
      _task(1, localDate: '2026-11-01'),
      _task(2, localDate: '2026-11-02'),
      _task(3, localDate: '2026-11-03'),
    ];

    test('Madagascar (UTC+3) : 23:59:59 locale, la tâche du jour n’est pas en retard', () {
      // 2026-11-02 20:59:59 UTC = 2026-11-02 23:59:59 à Madagascar.
      final now = DateTime.utc(2026, 11, 2, 20, 59, 59);
      expect(localDateIn(_mg, now), '2026-11-02');
      expect(_overdue(tasks, now), {_id(1)});
    });

    test('Madagascar : à minuit local pile, la tâche de la veille passe en retard', () {
      final now = DateTime.utc(2026, 11, 2, 21); // 2026-11-03 00:00:00 à Madagascar
      expect(localDateIn(_mg, now), '2026-11-03');
      expect(_overdue(tasks, now), {_id(1), _id(2)});
    });

    test('Madagascar : 00:00:01 locale le 3, la tâche du 3 n’est pas en retard', () {
      expect(_overdue(tasks, DateTime.utc(2026, 11, 2, 21, 0, 1)), {_id(1), _id(2)});
    });

    test('UTC : bascule à 00:00 UTC', () {
      final utcTasks = [
        _task(1, farmId: _farmUtc, localDate: '2026-11-01'),
        _task(2, farmId: _farmUtc, localDate: '2026-11-02'),
        _task(3, farmId: _farmUtc, localDate: '2026-11-03'),
      ];
      expect(_overdue(utcTasks, DateTime.utc(2026, 11, 2, 23, 59, 59)), {_id(1)});
      expect(_overdue(utcTasks, DateTime.utc(2026, 11, 3)), {_id(1), _id(2)});
    });

    test('l’instant seul compte : même résultat pour un DateTime local ou UTC', () {
      final utc = DateTime.utc(2026, 11, 2, 21);
      final local = DateTime.fromMillisecondsSinceEpoch(utc.millisecondsSinceEpoch);
      expect(local.isUtc, isFalse);
      expect(_overdue(tasks, local), _overdue(tasks, utc));
    });

    test('une tâche ouverte devient « terminée » : plus en retard', () {
      final now = DateTime.utc(2026, 11, 5, 12);
      expect(_overdue([_task(1, localDate: '2026-11-01')], now), {_id(1)});
      expect(_overdue([_task(1, localDate: '2026-11-01', status: 'done')], now), isEmpty);
    });
  });

  group('overdueTaskIds : plusieurs fermes', () {
    test('le même instant donne un « aujourd’hui » différent par ferme', () {
      // 2026-11-02 22:00 UTC : encore le 2 en UTC, déjà le 3 à Madagascar.
      final now = DateTime.utc(2026, 11, 2, 22);
      final tasks = [
        _task(1, farmId: _farmMg, localDate: '2026-11-02', title: 'Madagascar'),
        _task(2, farmId: _farmUtc, localDate: '2026-11-02', title: 'UTC'),
        _task(3, farmId: _farmMg, localDate: '2026-11-03', title: 'Madagascar jour'),
        _task(4, farmId: _farmUtc, localDate: '2026-11-01', title: 'UTC veille'),
      ];
      expect(_overdue(tasks, now), {_id(1), _id(4)});
    });

    test('fuseau absent, vide ou non pris en charge : jamais en retard, les autres fermes restent classées', () {
      final now = DateTime.utc(2026, 11, 5, 12);
      final farms = [
        _farm(_farmMg, _mg),
        _farm(_farmBadZone, 'Europe/Paris'),
        _farm(_farmEmptyZone, ''),
        _farm(_farmUtc, 'utc+3'),
      ];
      final tasks = [
        _task(1, farmId: _farmMg),
        _task(2, farmId: _farmBadZone),
        _task(3, farmId: _farmEmptyZone),
        _task(4, farmId: _farmUtc),
      ];
      expect(_overdue(tasks, now, farms), {_id(1)});
    });

    test('ferme hors du périmètre autorisé ou périmètre vide : jamais en retard', () {
      final now = DateTime.utc(2026, 11, 5, 12);
      final tasks = [_task(1, farmId: _farmMg), _task(2, farmId: _farmOutOfScope)];
      expect(_overdue(tasks, now), {_id(1)});
      expect(_overdue(tasks, now, const []), isEmpty);
    });

    test('date invalide sur une tâche : seule cette tâche est ignorée', () {
      final now = DateTime.utc(2026, 11, 5, 12);
      final tasks = [_task(1, localDate: '2026-02-30'), _task(2, localDate: ''), _task(3, localDate: '2026-11-01')];
      expect(_overdue(tasks, now), {_id(3)});
    });
  });

  group('écran Tâches', () {
    // Instant figé : 2026-11-02 22:00 UTC → le 2 en UTC, le 3 à Madagascar.
    final now = DateTime.utc(2026, 11, 2, 22);

    final tasks = <TaskItem>[
      _task(1, farmId: _farmMg, title: 'Récolte tardive', localDate: '2026-11-02'), // retard (Madagascar)
      _task(2, farmId: _farmUtc, title: 'Récolte du jour', localDate: '2026-11-02'), // pas en retard (UTC)
      _task(3, farmId: _farmUtc, title: 'Récolte ancienne', localDate: '2026-10-20', status: 'in_progress'),
      _task(4, farmId: _farmMg, title: 'Soin avancé', localDate: '2026-11-05'),
      _task(5, farmId: _farmMg, title: 'Récolte terminée', localDate: '2026-10-01', status: 'done'),
      _task(6, farmId: _farmUtc, title: 'Récolte annulée', localDate: '2026-10-01', status: 'cancelled'),
      _task(7, farmId: _farmMg, title: 'Date invalide', localDate: '2026-02-30'),
      _task(8, farmId: _farmBadZone, title: 'Fuseau invalide', localDate: '2020-01-01'),
      _task(9, farmId: _farmOutOfScope, title: 'Ferme inconnue', localDate: '2020-01-01'),
      _task(10, farmId: _farmUtc, title: 'Soumise ancienne', localDate: '2026-09-30', status: 'submitted'),
    ];

    // Ordre d'arrivée de la liste : doit rester celui de l'écran (le tri n'est pas touché).
    const openTitles = [
      'Récolte tardive',
      'Récolte du jour',
      'Récolte ancienne',
      'Soin avancé',
      'Date invalide',
      'Fuseau invalide',
      'Ferme inconnue',
      'Soumise ancienne',
    ];
    const overdueTitles = ['Récolte tardive', 'Récolte ancienne', 'Soumise ancienne'];

    var loads = 0;

    /// Par défaut vue « Toutes les fermes » : le périmètre autorisé couvre les trois fermes fictives.
    Future<ProviderContainer> pumpScreen(
      WidgetTester tester, {
      required Size size,
      bool consolidated = true,
      List<TaskItem>? list,
      DateTime? at,
    }) async {
      loads = 0;
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            clockProvider.overrideWithValue(() => at ?? now),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [
                  _farmEntry(_farmMg, 'Ferme Mada', _mg),
                  _farmEntry(_farmUtc, 'Ferme UTC', 'UTC'),
                  _farmEntry(_farmBadZone, 'Ferme zone inconnue', 'Europe/Paris'),
                ],
                'canConsolidate': consolidated,
              }),
            ),
            tasksProvider.overrideWith((ref) async {
              loads++;
              return list ?? tasks;
            }),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      if (consolidated) {
        container.read(farmSelectionProvider.notifier).select(allFarmsSelection);
        await tester.pumpAndSettle();
      }
      return container;
    }

    Finder badge(int n) => find.byKey(Key('task-overdue-${_id(n)}'));

    Finder overdueChip() => find.byKey(const Key('tasks-filter-overdue'));

    bool chipSelected(WidgetTester tester) => tester.widget<FilterChip>(overdueChip()).selected;

    /// Titres affichés (tableau ou cartes), dans l'ordre d'écran, parmi les titres connus.
    List<String> shown(WidgetTester tester) {
      final known = {for (final t in tasks) t.title};
      final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>();
      return [
        for (final text in texts)
          if (known.contains(text)) text,
      ];
    }

    for (final (name, size, isTable) in [
      ('desktop', const Size(1400, 1600), true),
      ('mobile', const Size(400, 2400), false),
    ]) {
      group(name, () {
        testWidgets('filtre désactivé par défaut : tout l’affichage habituel, repère sur les seules tâches en retard', (
          tester,
        ) async {
          await pumpScreen(tester, size: size);
          expect(find.byType(DataTable), isTable ? findsOneWidget : findsNothing);
          expect(find.byType(TaskCardList), isTable ? findsNothing : findsOneWidget);

          expect(find.text('En retard'), findsNWidgets(1 + overdueTitles.length)); // chip + repères
          expect(overdueChip(), findsOneWidget);
          expect(chipSelected(tester), isFalse);
          expect(shown(tester), openTitles, reason: 'états ouverts par défaut, ordre reçu conservé');
          for (final n in [1, 3, 10]) {
            expect(badge(n), findsOneWidget, reason: 'tâche $n en retard');
          }
          for (final n in [2, 4, 5, 6, 7, 8, 9]) {
            expect(badge(n), findsNothing, reason: 'tâche $n pas en retard');
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('activer puis désactiver le filtre, sans rechargement', (tester) async {
          await pumpScreen(tester, size: size);
          expect(loads, 1);

          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(chipSelected(tester), isTrue);
          expect(shown(tester), overdueTitles);

          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(chipSelected(tester), isFalse);
          expect(shown(tester), openTitles);
          expect(loads, 1, reason: 'aucune requête supplémentaire');
        });

        testWidgets('le repère reste lisible sans couleur : libellé et icône', (tester) async {
          await pumpScreen(tester, size: size);
          final marker = badge(1);
          expect(find.descendant(of: marker, matching: find.text('En retard')), findsOneWidget);
          expect(find.descendant(of: marker, matching: find.byIcon(Icons.alarm)), findsOneWidget);
          expect(find.text('À faire'), findsWidgets, reason: 'le badge d’état reste affiché à côté du repère');
        });

        testWidgets('combiné à la recherche', (tester) async {
          await pumpScreen(tester, size: size);
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField), 'ancienne');
          await tester.pumpAndSettle();
          expect(shown(tester), ['Récolte ancienne', 'Soumise ancienne']);

          await tester.enterText(find.byType(TextField), 'RÉCOLTE');
          await tester.pumpAndSettle();
          expect(shown(tester), ['Récolte tardive', 'Récolte ancienne'], reason: 'recherche insensible à la casse');

          await tester.enterText(find.byType(TextField), 'du jour');
          await tester.pumpAndSettle();
          expect(shown(tester), isEmpty, reason: 'tâche du jour non en retard');
          expect(find.text('Aucune tâche'), findsOneWidget);

          await tester.enterText(find.byType(TextField), '');
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(shown(tester), openTitles);
        });

        testWidgets('combiné aux filtres d’état : terminées et annulées jamais en retard', (tester) async {
          await pumpScreen(tester, size: size);
          await tester.tap(find.widgetWithText(FilterChip, 'Terminée'));
          await tester.tap(find.widgetWithText(FilterChip, 'Annulée'));
          await tester.pumpAndSettle();
          expect(shown(tester), contains('Récolte terminée'));
          expect(shown(tester), contains('Récolte annulée'));
          expect(badge(5), findsNothing);
          expect(badge(6), findsNothing);

          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(shown(tester), overdueTitles);

          // Plus aucun état ouvert retenu : seules terminée/annulée restent, donc rien en retard.
          for (final label in ['À faire', 'En cours', 'Soumise à validation']) {
            await tester.tap(find.widgetWithText(FilterChip, label));
          }
          await tester.pumpAndSettle();
          expect(shown(tester), isEmpty);
          expect(find.text('Aucune tâche'), findsOneWidget);
        });

        testWidgets('état « Soumise à validation » seul : filtre En retard garde la tâche ancienne', (tester) async {
          await pumpScreen(tester, size: size);
          for (final label in ['À faire', 'En cours']) {
            await tester.tap(find.widgetWithText(FilterChip, label));
          }
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(shown(tester), ['Soumise ancienne']);
        });

        testWidgets('date, fuseau ou ferme invalides : affichage normal, jamais en retard, sans erreur', (
          tester,
        ) async {
          await pumpScreen(tester, size: size);
          for (final title in ['Date invalide', 'Fuseau invalide', 'Ferme inconnue']) {
            expect(find.text(title), findsOneWidget, reason: '$title reste visible sans filtre');
          }
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          for (final title in ['Date invalide', 'Fuseau invalide', 'Ferme inconnue']) {
            expect(find.text(title), findsNothing, reason: '$title exclue du filtre');
          }
          expect(tester.takeException(), isNull);
        });

        testWidgets('liste sans tâche en retard : filtre actif vide, message habituel', (tester) async {
          await pumpScreen(tester, size: size, list: [tasks[1], tasks[3]]);
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(shown(tester), isEmpty);
          expect(find.text('Aucune tâche'), findsOneWidget);
        });

        testWidgets('l’instant de l’horloge fait basculer le retard à minuit de la ferme', (tester) async {
          // 2026-11-02 20:59:59 UTC = 23:59:59 à Madagascar : la tâche du 2 n’est pas encore en retard.
          await pumpScreen(tester, size: size, at: DateTime.utc(2026, 11, 2, 20, 59, 59));
          expect(badge(1), findsNothing);
          expect(badge(3), findsOneWidget);
          await tester.pumpWidget(const SizedBox());
          // 21:00:00 UTC = 00:00 le 3 à Madagascar : elle l’est.
          await pumpScreen(tester, size: size, at: DateTime.utc(2026, 11, 2, 21));
          expect(badge(1), findsOneWidget);
          expect(badge(2), findsNothing, reason: 'ferme UTC : encore le 2');
        });

        testWidgets('vue consolidée : nom de ferme conservé et retard calculé par ferme', (tester) async {
          await pumpScreen(tester, size: size);
          expect(find.textContaining('Vue consolidée'), findsOneWidget);
          expect(find.textContaining('Ferme Mada'), findsWidgets);
          expect(find.textContaining('Ferme UTC'), findsWidgets);
          expect(badge(1), findsOneWidget, reason: 'Madagascar : déjà le 3');
          expect(badge(2), findsNothing, reason: 'UTC : encore le 2');
          expect(badge(3), findsOneWidget);
        });

        testWidgets('une seule ferme choisie : seules ses tâches sont classées, autres fermes hors périmètre', (
          tester,
        ) async {
          await pumpScreen(tester, size: size, consolidated: false);
          expect(find.textContaining('Vue consolidée'), findsNothing);
          expect(badge(1), findsOneWidget, reason: 'ferme choisie (Madagascar)');
          expect(badge(3), findsNothing, reason: 'ferme UTC hors du périmètre choisi');
          expect(badge(10), findsNothing);
          await tester.tap(overdueChip());
          await tester.pumpAndSettle();
          expect(shown(tester), ['Récolte tardive']);
        });

        testWidgets('aucun débordement de mise en page avec les repères', (tester) async {
          await pumpScreen(tester, size: size);
          await tester.tap(find.widgetWithText(FilterChip, 'Terminée'));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
        });
      });
    }

    testWidgets('téléphone étroit : puce et repères sans débordement', (tester) async {
      await pumpScreen(tester, size: const Size(320, 2400));
      expect(badge(1), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('écran Tâches : chargement et erreur', () {
    testWidgets('liste en erreur : message d’erreur habituel, puce toujours présente, aucun plantage', (tester) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 22)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmMg, 'Ferme Mada', _mg)],
                'canConsolidate': false,
              }),
            ),
            tasksProvider.overrideWith((ref) async => throw StateError('échec fictif')),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('tasks-filter-overdue')), findsOneWidget);
      expect(find.byType(TaskOverdueBadge), findsNothing);
      expect(find.byType(DataTable), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('vues sans repère par défaut (autres écrans inchangés)', () {
    testWidgets('TaskTable et TaskCardList sans overdueTaskIds n’affichent aucun repère', (tester) async {
      tester.view.physicalSize = const Size(1400, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final list = [_task(1), _task(2, title: 'Autre')];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  TaskTable(tasks: list),
                  TaskCardList(tasks: list),
                ],
              ),
            ),
          ),
        ),
      );
      expect(find.byType(TaskOverdueBadge), findsNothing);
      expect(find.text('En retard'), findsNothing);
    });
  });
}
