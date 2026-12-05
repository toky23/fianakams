import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/tasks/data/tasks_repository.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/presentation/task_views.dart';
import 'package:fianakams/features/tasks/presentation/tasks_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

const _orgId = '00000000-0000-4000-8000-000000000b01';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

const _absent = Object();

/// Tâche entièrement fictive ; `activity` absent si [activity] vaut [_absent].
Map<String, dynamic> _taskJson({
  int n = 1,
  Object? activity = _absent,
  String title = 'Tâche fictive',
  String status = 'todo',
  String priority = 'normal',
}) => {
  'id': _id(n),
  'organizationId': _orgId,
  'farmId': _id(100),
  if (!identical(activity, _absent)) 'activity': activity,
  'title': title,
  'assigneeUserId': _id(200),
  'localDate': '2026-11-0$n',
  'priority': priority,
  'status': status,
};

Map<String, dynamic> _farmEntry() => {
  'farm': {
    'id': _id(100),
    'organizationId': _orgId,
    'name': 'Site fictif',
    'region': 'Région fictive',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': 'Indian/Antananarivo',
    'activities': <String>[],
    'isFictitious': true,
  },
  'access': {
    'roles': ['employee'],
    'financeAccess': 'none',
    'viaOrganization': false,
  },
};

class _FakeSource implements JsonSource {
  _FakeSource(this.items);
  final List<Map<String, dynamic>> items;
  final paths = <String>[];

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) async {
    paths.add(path);
    return items;
  }

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) =>
      throw UnimplementedError('lecture unitaire non utilisée');
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('TaskItem.fromJson : activité nulle', () {
    test('null explicite : tâche conservée, aucune activité inventée', () {
      final task = TaskItem.fromJson(_taskJson(activity: null));
      expect(task.activity, isNull);
      expect(task.title, 'Tâche fictive');
      expect(task.status, TaskStatus.todo);
      expect(task.priority, TaskPriority.normal);
    });

    test('clé absente : le contrat l’exige, erreur de format conservée', () {
      expect(() => TaskItem.fromJson(_taskJson()), throwsFormatException);
    });

    test('activités historiques inchangées', () {
      expect(TaskItem.fromJson(_taskJson(activity: 'crops')).activity, Activity.crops);
      expect(TaskItem.fromJson(_taskJson(activity: 'poultry')).activity, Activity.poultry);
      expect(TaskItem.fromJson(_taskJson(activity: 'pigs')).activity, Activity.pigs);
    });

    test('valeurs d’activité invalides restent strictes', () {
      for (final value in ['lodging', 'futur', '', 'Crops', ' crops']) {
        expect(() => TaskItem.fromJson(_taskJson(activity: value)), throwsFormatException, reason: value);
      }
      expect(() => TaskItem.fromJson(_taskJson(activity: 3)), throwsA(isA<TypeError>()));
    });

    test('les autres champs restent stricts avec une activité nulle', () {
      expect(() => TaskItem.fromJson(_taskJson(activity: null, status: 'inconnu')), throwsFormatException);
      expect(() => TaskItem.fromJson(_taskJson(activity: null, priority: 'urgent')), throwsFormatException);
      expect(() => TaskItem.fromJson({..._taskJson(activity: null), 'title': null}), throwsA(isA<TypeError>()));
      expect(() => TaskItem.fromJson(_taskJson(activity: null)..remove('assigneeUserId')), throwsA(isA<TypeError>()));
    });

    test('le dépôt garde toutes les tâches d’une liste mixte, dans l’ordre reçu', () async {
      final source = _FakeSource([
        _taskJson(n: 1, activity: 'crops', title: 'Avec cultures'),
        _taskJson(n: 2, activity: null, title: 'Sans activité'),
        _taskJson(n: 3, activity: 'pigs', title: 'Avec porcs'),
      ]);
      final tasks = await TasksRepository(source).listTasks(_orgId, _id(100));
      expect(tasks.map((t) => t.title), ['Avec cultures', 'Sans activité', 'Avec porcs']);
      expect(tasks.map((t) => t.activity), [Activity.crops, isNull, Activity.pigs]);
      expect(source.paths, ['/v1/organizations/$_orgId/farms/${_id(100)}/tasks']);
    });
  });

  group('affichage des tâches sans activité', () {
    final mixed = [
      TaskItem.fromJson(_taskJson(n: 1, activity: 'crops', title: 'Tâche avec activité')),
      TaskItem.fromJson(_taskJson(n: 2, activity: null, title: 'Tâche sans activité', priority: 'high')),
    ];

    Future<void> setSize(WidgetTester tester, Size size) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    testWidgets('tableau : les deux tâches sont visibles', (tester) async {
      await setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TaskTable(tasks: mixed)),
        ),
      );
      expect(find.text('Tâche avec activité'), findsOneWidget);
      expect(find.text('Tâche sans activité'), findsOneWidget);
      expect(find.text('Haute'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cartes : les deux tâches sont visibles', (tester) async {
      await setSize(tester, const Size(400, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TaskCardList(tasks: mixed)),
        ),
      );
      expect(find.text('Tâche avec activité'), findsOneWidget);
      expect(find.text('Tâche sans activité'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('écran des tâches : liste mixte lue depuis le JSON, filtres et recherche inchangés', (tester) async {
      await setSize(tester, const Size(1400, 2400));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry()],
                'canConsolidate': false,
              }),
            ),
            tasksProvider.overrideWith(
              (ref) async => [
                for (final json in [
                  _taskJson(n: 1, activity: 'crops', title: 'Tâche avec activité'),
                  _taskJson(n: 2, activity: null, title: 'Tâche sans activité'),
                  _taskJson(n: 3, activity: null, title: 'Tâche sans activité terminée', status: 'done'),
                ])
                  TaskItem.fromJson(json),
              ],
            ),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Tâche avec activité'), findsOneWidget);
      expect(find.text('Tâche sans activité'), findsOneWidget);
      expect(find.text('Tâche sans activité terminée'), findsNothing, reason: 'filtre d’état par défaut inchangé');

      await tester.tap(find.widgetWithText(FilterChip, 'Terminée'));
      await tester.pumpAndSettle();
      expect(find.text('Tâche sans activité terminée'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'sans activité');
      await tester.pumpAndSettle();
      expect(find.text('Tâche avec activité'), findsNothing);
      expect(find.text('Tâche sans activité'), findsOneWidget);
      expect(find.text('Tâche sans activité terminée'), findsOneWidget);
    });
  });
}
