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

Map<String, dynamic> _taskJson(int n, {required String title, Map<String, dynamic> extra = const {}}) => {
  'id': _id(n),
  'organizationId': _orgId,
  'farmId': _farmA,
  'activity': null,
  'title': title,
  'assigneeUserId': _id(200),
  'localDate': '2026-11-${n.toString().padLeft(2, '0')}',
  'priority': 'normal',
  'status': 'todo',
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
  _RecordingSource(this.tasks);
  final List<Map<String, dynamic>> tasks;
  final requests = <String>[];

  @override
  Future<Map<String, dynamic>> get(String path, {Map<String, String>? query}) async {
    requests.add(path);
    throw StateError('requête inattendue : $path');
  }

  @override
  Future<List<Map<String, dynamic>>> getAll(String path, {Map<String, String>? query}) async {
    requests.add(path);
    return tasks;
  }
}

const _multiline = 'Première note\nDeuxième note\n\n  Quatrième note indentée ';
final _exactLimit = '${'n' * 1990}FIN-LIMITE';
final _tooLong = '${'n' * 2000}x';
// 2000 émojis : 2000 caractères Unicode mais 4000 unités UTF-16.
final _emojiLimit = '\u{1F331}' * 2000;
final _emojiTooLong = '\u{1F331}' * 2001;

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('TaskItem.fromJson : notes', () {
    test('texte valide conservé tel que reçu, retours à la ligne et espaces compris', () {
      expect(_task({'notes': 'Prévenir le responsable.'}).notes, 'Prévenir le responsable.');
      expect(_task({'notes': _multiline}).notes, _multiline);
      expect(_task({'notes': ' texte entouré '}).notes, ' texte entouré ');
    });

    test('longueur : 2000 caractères acceptés, 2001 ignorés, comptés en caractères Unicode', () {
      expect(taskNotesMaxLength, 2000);
      expect(_exactLimit.length, 2000);
      expect(_task({'notes': _exactLimit}).notes, _exactLimit);
      expect(_task({'notes': _tooLong}).notes, isNull);
      expect(_task({'notes': _emojiLimit}).notes, _emojiLimit);
      expect(_task({'notes': _emojiTooLong}).notes, isNull);
    });

    test('champ absent (ancien format) : tâche lue, rien d’inventé', () {
      final task = TaskItem.fromJson(_taskJson(1, title: 'Ancienne tâche'));
      expect(task.notes, isNull);
      expect(task.instructions, isNull);
      expect(task.hasInstructionDetails, isFalse);
      expect(task.title, 'Ancienne tâche');
    });

    test('nul, vide, blanc, non textuel ou trop long : ignoré sans faire échouer la tâche', () {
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
        _tooLong,
      ]) {
        final task = _task({'notes': value, 'instructions': 'Consigne conservée', 'scheduledTime': '08:15'});
        expect(task.notes, isNull, reason: '$value');
        expect(task.instructions, 'Consigne conservée', reason: '$value');
        expect(task.scheduledTime, '08:15', reason: '$value');
        expect(task.title, 'Tâche fictive');
      }
    });

    test('notes et instructions sont indépendantes', () {
      final both = _task({'instructions': 'Consigne A', 'notes': 'Note B'});
      expect(both.instructions, 'Consigne A');
      expect(both.notes, 'Note B');
      expect(both.hasInstructionDetails, isTrue);

      final notesOnly = _task({'notes': 'Note seule'});
      expect(notesOnly.instructions, isNull);
      expect(notesOnly.hasInstructionDetails, isTrue);

      final instructionsOnly = _task({'instructions': 'Consigne seule'});
      expect(instructionsOnly.notes, isNull);
      expect(instructionsOnly.hasInstructionDetails, isTrue);

      expect(_task({'instructions': null, 'notes': null}).hasInstructionDetails, isFalse);
    });

    test('les champs obligatoires restent stricts', () {
      expect(() => _task({'status': 'inconnu', 'notes': 'x'}), throwsFormatException);
    });
  });

  group('TaskTable et TaskCardList hors écran Tâches', () {
    final tasks = [
      _task({'notes': 'Note cachée'}),
    ];

    testWidgets('sans rappel d’ouverture : aucune note, aucune ligne ni bouton actif', (tester) async {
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
      expect(find.textContaining('Note cachée'), findsNothing);
      expect(find.text('Voir les consignes'), findsNothing);
      expect(find.byIcon(Icons.notes), findsNothing);
      expect(tester.widget<DataTable>(find.byType(DataTable)).rows.single.onSelectChanged, isNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('écran Tâches : consignes complémentaires en lecture', () {
    final tasks = [
      _taskJson(1, title: 'Deux textes', extra: {'instructions': 'Consigne de la tâche 1.', 'notes': _multiline}),
      _taskJson(2, title: 'Note seule', extra: {'notes': 'Note propre à la tâche 2.'}),
      _taskJson(3, title: 'Consigne seule', extra: {'instructions': 'Consigne propre à la tâche 3.'}),
      _taskJson(4, title: 'Ni consigne ni note'),
      _taskJson(5, title: 'Valeurs ignorées', extra: {'instructions': '  ', 'notes': '   '}),
      _taskJson(6, title: 'Note numérique', extra: {'notes': 42}),
      _taskJson(7, title: 'Note nulle', extra: {'notes': null}),
      _taskJson(8, title: 'Note trop longue', extra: {'notes': _tooLong}),
      _taskJson(9, title: 'Note à la limite', extra: {'notes': _exactLimit}),
    ];
    final openable = ['Deux textes', 'Note seule', 'Consigne seule', 'Note à la limite'];
    final allTitles = [for (final t in tasks) t['title']! as String];

    late _RecordingSource source;

    Future<void> pumpScreen(WidgetTester tester, Size size) async {
      source = _RecordingSource(tasks);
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
                'items': [_farmEntry(_farmA, 'Ferme A')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(TasksRepository(source)),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    final dialog = find.byKey(const Key('task-instructions-dialog'));
    final instructionsHeading = find.byKey(const Key('task-instructions-heading'));
    final instructionsText = find.byKey(const Key('task-instructions-text'));
    final notesHeading = find.byKey(const Key('task-notes-heading'));
    final notesText = find.byKey(const Key('task-notes-text'));
    final close = find.byKey(const Key('task-instructions-close'));

    String shown(WidgetTester tester, Finder text) => tester.widget<SelectableText>(text).data!;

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

        testWidgets('la liste n’expose aucune note et garde toutes les tâches', (tester) async {
          await pumpScreen(tester, size);
          for (final title in allTitles) {
            expect(find.text(title), findsOneWidget, reason: title);
          }
          expect(find.textContaining('Note propre'), findsNothing);
          expect(find.textContaining('Première note'), findsNothing);
          expect(find.textContaining('FIN-LIMITE'), findsNothing);
          expect(find.text('Consignes complémentaires'), findsNothing);
          expect(dialog, findsNothing);
        });

        testWidgets('seules les tâches avec consigne ou note valide sont ouvrables', (tester) async {
          await pumpScreen(tester, size);
          if (isTable) {
            final rows = tester.widget<DataTable>(find.byType(DataTable)).rows;
            final opened = [
              for (final row in rows)
                if (row.onSelectChanged != null) ((row.cells.first.child as Row).children.first as Flexible).child,
            ].map((w) => (w as Text).data).toList();
            expect(opened, unorderedEquals(openable));
          } else {
            expect(find.text('Voir les consignes'), findsNWidgets(openable.length));
          }
        });

        testWidgets('deux textes distincts : deux sections séparées, dans l’ordre', (tester) async {
          await pumpScreen(tester, size);
          await open(tester, 'Deux textes');
          expect(dialog, findsOneWidget);
          expect(find.descendant(of: dialog, matching: find.text('Deux textes')), findsOneWidget);
          expect(find.text('Consignes'), findsOneWidget);
          expect(find.text('Consignes complémentaires'), findsOneWidget);
          expect(shown(tester, instructionsText), 'Consigne de la tâche 1.');
          expect(shown(tester, notesText), _multiline);
          expect(tester.getTopLeft(instructionsHeading).dy, lessThan(tester.getTopLeft(instructionsText).dy));
          expect(tester.getTopLeft(instructionsText).dy, lessThan(tester.getTopLeft(notesHeading).dy));
          expect(tester.getTopLeft(notesHeading).dy, lessThan(tester.getTopLeft(notesText).dy));
          expect(find.textContaining('Note propre'), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('note seule : seule la section complémentaire est montrée', (tester) async {
          await pumpScreen(tester, size);
          await open(tester, 'Note seule');
          expect(dialog, findsOneWidget);
          expect(find.text('Consignes complémentaires'), findsOneWidget);
          expect(find.text('Consignes'), findsNothing);
          expect(instructionsText, findsNothing);
          expect(shown(tester, notesText), 'Note propre à la tâche 2.');
          expect(find.textContaining('Consigne de la tâche 1'), findsNothing);
          expect(find.textContaining('Première note'), findsNothing);
        });

        testWidgets('consigne seule : affichage inchangé, sans section complémentaire', (tester) async {
          await pumpScreen(tester, size);
          await open(tester, 'Consigne seule');
          expect(find.text('Consignes'), findsOneWidget);
          expect(find.text('Consignes complémentaires'), findsNothing);
          expect(notesText, findsNothing);
          expect(shown(tester, instructionsText), 'Consigne propre à la tâche 3.');
        });

        testWidgets('ni consigne ni note valide : aucun détail ne s’ouvre', (tester) async {
          await pumpScreen(tester, size);
          if (isTable) {
            for (final title in [
              'Ni consigne ni note',
              'Valeurs ignorées',
              'Note numérique',
              'Note nulle',
              'Note trop longue',
            ]) {
              await tester.tap(find.text(title));
              await tester.pumpAndSettle();
              expect(dialog, findsNothing, reason: title);
            }
          } else {
            expect(find.text('Voir les consignes'), findsNWidgets(openable.length));
          }
          expect(find.text('Consignes complémentaires'), findsNothing);
          expect(tester.takeException(), isNull);
        });

        testWidgets('note à la limite : texte complet, défilement, Fermer accessible', (tester) async {
          await pumpScreen(tester, size);
          await open(tester, 'Note à la limite');
          expect(shown(tester, notesText), _exactLimit);
          await tester.drag(notesText, const Offset(0, -3000));
          await tester.pumpAndSettle();
          expect(close.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          await tester.tap(close);
          await tester.pumpAndSettle();
          expect(dialog, findsNothing);
        });

        testWidgets('aucune requête supplémentaire pour ouvrir ou fermer', (tester) async {
          await pumpScreen(tester, size);
          final requestsAfterLoad = List.of(source.requests);
          expect(requestsAfterLoad, everyElement(endsWith('/tasks')));
          for (final title in ['Deux textes', 'Note seule', 'Consigne seule']) {
            await open(tester, title);
            expect(dialog, findsOneWidget, reason: title);
            await tester.tap(close);
            await tester.pumpAndSettle();
            expect(dialog, findsNothing, reason: title);
          }
          expect(source.requests, requestsAfterLoad);
        });

        testWidgets('recherche : porte sur le titre seulement, jamais sur les notes', (tester) async {
          await pumpScreen(tester, size);
          await tester.enterText(find.byType(TextField), 'Note propre');
          await tester.pumpAndSettle();
          expect(find.text('Aucune tâche'), findsOneWidget);
          await tester.enterText(find.byType(TextField), 'Première note');
          await tester.pumpAndSettle();
          expect(find.text('Aucune tâche'), findsOneWidget);
          await tester.enterText(find.byType(TextField), 'Note se');
          await tester.pumpAndSettle();
          expect(find.text('Note seule'), findsOneWidget);
          expect(find.text('Deux textes'), findsNothing);
        });

        testWidgets('filtres préservés autour de l’ouverture d’une note', (tester) async {
          await pumpScreen(tester, size);
          await tester.enterText(find.byType(TextField), 'Note se');
          await tester.pumpAndSettle();
          await open(tester, 'Note seule');
          await tester.tap(close);
          await tester.pumpAndSettle();
          expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'Note se');
          expect(find.text('Note seule'), findsOneWidget);
          expect(find.text('Deux textes'), findsNothing);
        });
      });
    }

    testWidgets('téléphone étroit : détail à deux sections sans débordement', (tester) async {
      await pumpScreen(tester, const Size(320, 2400));
      await tester.tap(find.byKey(Key('task-instructions-open-${_id(1)}')));
      await tester.pumpAndSettle();
      expect(dialog, findsOneWidget);
      expect(notesText, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
