import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/organization/domain/organization.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:fianakams/features/tasks/data/tasks_repository.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/presentation/task_views.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Toutes les données de ce fichier sont fictives.

const _orgId = '00000000-0000-4000-8000-000000000b01';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

final _farmA = _id(101);
final _farmB = _id(102);

Map<String, dynamic> _taskJson(
  int n, {
  required String title,
  String? farmId,
  String status = 'todo',
  Map<String, dynamic> extra = const {},
}) => {
  'id': _id(n),
  'organizationId': _orgId,
  'farmId': farmId ?? _farmA,
  'activity': null,
  'title': title,
  'assigneeUserId': _id(200),
  'localDate': '2026-11-${n.toString().padLeft(2, '0')}',
  'priority': 'normal',
  'status': status,
  ...extra,
};

TaskItem _task(Map<String, dynamic> extra) => TaskItem.fromJson(_taskJson(1, title: 'Tâche fictive', extra: extra));

Map<String, dynamic> _farmEntry(String id, String name) => {
  'farm': {
    'id': id,
    'organizationId': _orgId,
    'name': name,
    'region': 'Région fictive',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': 'UTC',
    'activities': <String>[],
    'isFictitious': true,
  },
  'access': {
    'roles': ['employee'],
    'financeAccess': 'none',
    'viaOrganization': false,
  },
};

/// Source JSON fictive qui enregistre chaque requête reçue.
class _RecordingSource implements JsonSource {
  _RecordingSource(this.byFarm);
  final Map<String, List<Map<String, dynamic>>> byFarm;
  final requests = <String>[];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async {
    requests.add(path);
    throw StateError('requête inattendue : $path');
  }

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) async {
    requests.add(path);
    final farmId = path.split('/farms/')[1].split('/')[0];
    return byFarm[farmId] ?? const [];
  }
}

const _multiline = 'Première ligne\nDeuxième ligne\n\n  Quatrième ligne indentée';
final _long = '${List.generate(400, (i) => 'mot$i').join(' ')} FIN-DU-TEXTE-LONG';

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('TaskItem.fromJson : instructions', () {
    test('texte valide conservé tel que reçu, retours à la ligne compris', () {
      expect(_task({'instructions': 'Vérifier les abreuvoirs.'}).instructions, 'Vérifier les abreuvoirs.');
      expect(_task({'instructions': _multiline}).instructions, _multiline);
      expect(_task({'instructions': _long}).instructions, _long);
    });

    test('champ absent (ancien format) : tâche lue, rien d’inventé', () {
      final task = TaskItem.fromJson(_taskJson(1, title: 'Ancienne tâche'));
      expect(task.instructions, isNull);
      expect(task.title, 'Ancienne tâche');
    });

    test('nul, vide, blanc ou type invalide : ignoré sans faire échouer la tâche', () {
      for (final value in <Object?>[
        null,
        '',
        '   ',
        '\n\t',
        42,
        1.5,
        true,
        <String>['a'],
        <String, Object?>{'a': 1},
      ]) {
        final task = _task({'instructions': value, 'scheduledTime': '08:15'});
        expect(task.instructions, isNull, reason: '$value');
        expect(task.scheduledTime, '08:15', reason: '$value');
        expect(task.title, 'Tâche fictive');
      }
    });

    test('les champs obligatoires restent stricts', () {
      expect(() => _task({'status': 'inconnu', 'instructions': 'x'}), throwsFormatException);
    });
  });

  group('TaskTable et TaskCardList hors écran Tâches', () {
    final tasks = [
      _task({'instructions': 'Consigne cachée'}),
    ];

    testWidgets('sans rappel d’ouverture : aucune consigne, aucune ligne ni bouton actif', (tester) async {
      tester.view.physicalSize = const Size(1400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                TaskTable(tasks: tasks),
                TaskCardList(tasks: tasks),
              ],
            ),
          ),
        ),
      );
      expect(find.textContaining('Consigne cachée'), findsNothing);
      expect(find.text('Voir les consignes'), findsNothing);
      expect(find.byIcon(Icons.notes), findsNothing);
      expect(tester.widget<DataTable>(find.byType(DataTable)).rows.single.onSelectChanged, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('écran Tâches : consignes en lecture', () {
    final farmATasks = [
      _taskJson(1, title: 'Nourrir le lot', extra: {'instructions': _multiline}),
      _taskJson(2, title: 'Nettoyer la porcherie', extra: {'instructions': 'Consigne propre à la tâche 2.'}),
      _taskJson(3, title: 'Sans consigne'),
      _taskJson(4, title: 'Consigne nulle', extra: {'instructions': null}),
      _taskJson(5, title: 'Consigne vide', extra: {'instructions': ''}),
      _taskJson(6, title: 'Consigne blanche', extra: {'instructions': '   '}),
      _taskJson(7, title: 'Consigne numérique', extra: {'instructions': 42}),
      _taskJson(
        8,
        title: 'Consigne objet',
        extra: {
          'instructions': <String, Object?>{'a': 1},
        },
      ),
    ];
    final farmBTasks = [
      _taskJson(9, title: 'Tâche de la ferme B', farmId: _farmB, extra: {'instructions': 'Consigne de la ferme B.'}),
      _taskJson(10, title: 'Consigne très longue', farmId: _farmB, extra: {'instructions': _long}),
    ];
    final openable = ['Nourrir le lot', 'Nettoyer la porcherie', 'Tâche de la ferme B', 'Consigne très longue'];
    final allTitles = [
      for (final t in [...farmATasks, ...farmBTasks]) t['title']! as String,
    ];

    late _RecordingSource source;

    Future<void> pumpScreen(WidgetTester tester, Size size) async {
      source = _RecordingSource({_farmA: farmATasks, _farmB: farmBTasks});
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 1, 12)),
            currentOrganizationProvider.overrideWith(
              (ref) async => MyOrganization.fromJson({
                'organization': {
                  'id': _orgId,
                  'name': 'Entreprise fictive',
                  'currencyCode': 'MGA',
                  'currencyDecimals': 0,
                  'timezone': 'UTC',
                  'isFictitious': true,
                },
                'roles': ['admin'],
              }),
            ),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme A'), _farmEntry(_farmB, 'Ferme B')],
                'canConsolidate': true,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(TasksRepository(source)),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
      ProviderScope.containerOf(
        tester.element(find.byType(TasksScreen)),
      ).read(farmSelectionProvider.notifier).select(allFarmsSelection);
      await tester.pumpAndSettle();
    }

    final dialog = find.byKey(const Key('task-instructions-dialog'));
    final dialogText = find.byKey(const Key('task-instructions-text'));

    String shownText(WidgetTester tester) => tester.widget<SelectableText>(dialogText).data!;

    for (final (name, size, isTable) in [
      ('desktop', const Size(1400, 1600), true),
      ('mobile', const Size(400, 2400), false),
    ]) {
      group(name, () {
        /// Ouvre le détail de [title] : clic sur la ligne (tableau) ou bouton de la carte (mobile).
        Future<void> open(WidgetTester tester, String title) async {
          if (isTable) {
            await tester.tap(find.text(title));
          } else {
            final card = find.ancestor(of: find.text(title), matching: find.byType(Column)).first;
            await tester.tap(find.descendant(of: card, matching: find.text('Voir les consignes')));
          }
          await tester.pumpAndSettle();
        }

        testWidgets('la liste n’expose aucune consigne et garde toutes les tâches', (tester) async {
          await pumpScreen(tester, size);
          expect(isTable ? find.byType(DataTable) : find.byType(TaskCardList), findsOneWidget);
          for (final title in allTitles) {
            expect(find.text(title), findsOneWidget, reason: title);
          }
          expect(find.textContaining('Consigne propre'), findsNothing);
          expect(find.textContaining('Première ligne'), findsNothing);
          expect(find.textContaining('Consigne de la ferme B'), findsNothing);
          expect(find.textContaining('FIN-DU-TEXTE-LONG'), findsNothing);
          expect(dialog, findsNothing);
        });

        testWidgets('seules les tâches avec consignes valides sont ouvrables', (tester) async {
          await pumpScreen(tester, size);
          if (isTable) {
            final rows = tester.widget<DataTable>(find.byType(DataTable)).rows;
            final opened = [
              for (final row in rows)
                if (row.onSelectChanged != null) ((row.cells.first.child as Row).children.first as Flexible).child,
            ].map((w) => (w as Text).data).toList();
            expect(opened, unorderedEquals(openable));
            expect(find.byIcon(Icons.notes), findsNWidgets(openable.length));
          } else {
            expect(find.text('Voir les consignes'), findsNWidgets(openable.length));
          }
        });

        testWidgets('ouverture, texte multiligne, isolation entre tâches, fermeture, aucune requête', (tester) async {
          await pumpScreen(tester, size);
          final requestsAfterLoad = List.of(source.requests);
          expect(
            requestsAfterLoad,
            everyElement(endsWith('/tasks')),
            reason: 'seules les lectures de listes de tâches',
          );

          await open(tester, 'Nourrir le lot');
          expect(dialog, findsOneWidget);
          expect(find.descendant(of: dialog, matching: find.text('Nourrir le lot')), findsOneWidget);
          expect(shownText(tester), _multiline);
          expect(find.textContaining('Consigne propre'), findsNothing);
          expect(find.textContaining('Consigne de la ferme B'), findsNothing);

          await tester.tap(find.byKey(const Key('task-instructions-close')));
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
          for (final title in allTitles) {
            expect(find.text(title), findsOneWidget, reason: title);
          }

          await open(tester, 'Nettoyer la porcherie');
          expect(shownText(tester), 'Consigne propre à la tâche 2.');
          expect(find.textContaining('Première ligne'), findsNothing);
          await tester.tap(find.byKey(const Key('task-instructions-close')));
          await tester.pumpAndSettle();

          await open(tester, 'Tâche de la ferme B');
          expect(shownText(tester), 'Consigne de la ferme B.');
          await tester.tap(find.byKey(const Key('task-instructions-close')));
          await tester.pumpAndSettle();

          expect(source.requests, requestsAfterLoad, reason: 'aucun appel réseau pour lire ou fermer');
          expect(tester.takeException(), isNull);
        });

        testWidgets('texte long : défilement dans le détail, bouton Fermer toujours accessible', (tester) async {
          await pumpScreen(tester, size);
          await open(tester, 'Consigne très longue');
          final top = tester.getTopLeft(dialogText).dy;
          await tester.drag(dialogText, const Offset(0, -3000));
          await tester.pumpAndSettle();
          expect(tester.getTopLeft(dialogText).dy, lessThan(top), reason: 'le texte défile');
          expect(shownText(tester), _long);
          expect(find.byKey(const Key('task-instructions-close')).hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(find.byKey(const Key('task-instructions-close')));
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
        });

        testWidgets('recherche : porte sur le titre seulement, jamais sur les consignes', (tester) async {
          await pumpScreen(tester, size);
          await tester.enterText(find.byType(TextField), 'Consigne propre');
          await tester.pumpAndSettle();
          expect(find.text('Aucune tâche'), findsOneWidget);
          await tester.enterText(find.byType(TextField), 'porcherie');
          await tester.pumpAndSettle();
          expect(find.text('Nettoyer la porcherie'), findsOneWidget);
          expect(find.text('Nourrir le lot'), findsNothing);
          expect(find.textContaining('Consigne propre'), findsNothing);
        });

        testWidgets('filtres et tri préservés autour de l’ouverture', (tester) async {
          await pumpScreen(tester, size);
          List<String> order() {
            final texts = find.byType(Text).evaluate().map((e) => (e.widget as Text).data).whereType<String>();
            return [
              for (final text in texts)
                if (allTitles.contains(text)) text,
            ];
          }

          final before = order();
          expect(before, [
            'Nourrir le lot',
            'Nettoyer la porcherie',
            'Sans consigne',
            'Consigne nulle',
            'Consigne vide',
            'Consigne blanche',
            'Consigne numérique',
            'Consigne objet',
            'Tâche de la ferme B',
            'Consigne très longue',
          ]);
          await tester.enterText(find.byType(TextField), 'Tâche');
          await tester.pumpAndSettle();
          final filtered = order();
          expect(filtered, ['Tâche de la ferme B']);
          await open(tester, 'Tâche de la ferme B');
          await tester.tap(find.byKey(const Key('task-instructions-close')));
          await tester.pumpAndSettle();
          expect(order(), filtered);
          expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Tâche');
        });
      });
    }

    testWidgets('téléphone étroit : détail sans débordement', (tester) async {
      await pumpScreen(tester, const Size(320, 2400));
      await tester.tap(find.byKey(Key('task-instructions-open-${_id(1)}')));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
