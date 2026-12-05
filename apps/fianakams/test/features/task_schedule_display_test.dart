import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/presentation/task_views.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

String _id(int n) => '00000000-0000-4000-8000-${n.toString().padLeft(12, '0')}';

/// Tâche entièrement fictive ; [extra] ajoute ou remplace des champs optionnels.
Map<String, dynamic> _taskJson({int n = 1, String title = 'Tâche fictive', Map<String, dynamic> extra = const {}}) => {
  'id': _id(n),
  'organizationId': _id(900),
  'farmId': _id(100),
  'activity': null,
  'title': title,
  'assigneeUserId': _id(200),
  'localDate': '2026-11-0$n',
  'priority': 'normal',
  'status': 'todo',
  ...extra,
};

TaskItem _task(Map<String, dynamic> extra, {int n = 1, String title = 'Tâche fictive'}) =>
    TaskItem.fromJson(_taskJson(n: n, title: title, extra: extra));

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('TaskItem.fromJson : heure prévue et durée estimée', () {
    test('valeurs valides conservées telles quelles (heure locale, sans conversion)', () {
      final task = _task({'scheduledTime': '07:30', 'estimatedMinutes': 45});
      expect(task.scheduledTime, '07:30');
      expect(task.estimatedMinutes, 45);
    });

    test('bornes valides', () {
      expect(_task({'scheduledTime': '00:00'}).scheduledTime, '00:00');
      expect(_task({'scheduledTime': '23:59'}).scheduledTime, '23:59');
      expect(_task({'estimatedMinutes': 1}).estimatedMinutes, 1);
      expect(_task({'estimatedMinutes': 1440}).estimatedMinutes, 1440);
    });

    test('champs absents (ancienne réponse) : tâche lue, rien d’inventé', () {
      final task = TaskItem.fromJson(_taskJson());
      expect(task.scheduledTime, isNull);
      expect(task.estimatedMinutes, isNull);
      expect(task.title, 'Tâche fictive');
    });

    test('champs nuls : tâche lue, rien d’inventé', () {
      final task = _task({'scheduledTime': null, 'estimatedMinutes': null});
      expect(task.scheduledTime, isNull);
      expect(task.estimatedMinutes, isNull);
    });

    test('heure invalide ignorée seule : la durée valide et la tâche sont conservées', () {
      for (final value in <Object?>[
        '7:30',
        '24:00',
        '12:60',
        '07:30:00',
        '07h30',
        ' 07:30',
        '07:30\n',
        '',
        730,
        true,
      ]) {
        final task = _task({'scheduledTime': value, 'estimatedMinutes': 20});
        expect(task.scheduledTime, isNull, reason: '$value');
        expect(task.estimatedMinutes, 20, reason: '$value');
        expect(task.title, 'Tâche fictive');
        expect(task.status, TaskStatus.todo);
      }
    });

    test('durée invalide ignorée seule : l’heure valide et la tâche sont conservées', () {
      for (final value in <Object?>[
        0,
        -5,
        1441,
        12.5,
        30.0,
        '30',
        '',
        true,
        <int>[30],
      ]) {
        final task = _task({'scheduledTime': '08:15', 'estimatedMinutes': value});
        expect(task.estimatedMinutes, isNull, reason: '$value');
        expect(task.scheduledTime, '08:15', reason: '$value');
        expect(task.title, 'Tâche fictive');
      }
    });

    test('les champs obligatoires restent stricts', () {
      expect(() => _task({'status': 'inconnu', 'scheduledTime': '07:30'}), throwsFormatException);
      expect(() => TaskItem.fromJson(_taskJson()..remove('activity')), throwsFormatException);
      expect(() => TaskItem.fromJson(_taskJson()..remove('title')), throwsA(isA<TypeError>()));
    });
  });

  group('affichage', () {
    final tasks = [
      _task({'scheduledTime': '07:30', 'estimatedMinutes': 45}, n: 1, title: 'Avec heure et durée'),
      _task({'scheduledTime': '14:05'}, n: 2, title: 'Avec heure seule'),
      _task({'estimatedMinutes': 90}, n: 3, title: 'Avec durée seule'),
      _task({}, n: 4, title: 'Ancienne tâche'),
      _task({'scheduledTime': 'bad', 'estimatedMinutes': -1}, n: 5, title: 'Champs invalides'),
    ];

    void setSize(WidgetTester tester, Size size) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
    }

    /// Cellules d’une ligne du tableau, dans l’ordre des colonnes.
    List<String> row(WidgetTester tester, String title) {
      final tableRow = tester.widget<DataTable>(find.byType(DataTable)).rows.firstWhere((r) {
        final cell = r.cells.first.child;
        return cell is Text && cell.data == title;
      });
      return [
        for (final cell in tableRow.cells)
          switch (cell.child) {
            Text(:final data?) => data,
            _ => '',
          },
      ];
    }

    testWidgets('tableau desktop : colonnes Heure et Durée estimée', (tester) async {
      setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: TaskTable(tasks: tasks)),
        ),
      );
      expect(find.text('Heure'), findsOneWidget);
      expect(find.text('Durée estimée'), findsOneWidget);

      // Colonnes : Tâche, Prévue le, Heure, Durée estimée, Priorité, État.
      expect(row(tester, 'Avec heure et durée').sublist(2, 4), ['07:30', '45 min']);
      expect(row(tester, 'Avec heure seule').sublist(2, 4), ['14:05', '—']);
      expect(row(tester, 'Avec durée seule').sublist(2, 4), ['—', '90 min']);
      expect(row(tester, 'Ancienne tâche').sublist(2, 4), ['—', '—']);
      expect(row(tester, 'Champs invalides').sublist(2, 4), ['—', '—']);
      expect(find.text('Champs invalides'), findsOneWidget, reason: 'tâche non perdue');
      expect(tester.takeException(), isNull);
    });

    testWidgets('tableau desktop en vue consolidée : colonne Ferme conservée', (tester) async {
      setSize(tester, const Size(1400, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TaskTable(tasks: tasks, farmLabel: (_) => 'Site fictif'),
          ),
        ),
      );
      expect(find.text('Ferme'), findsOneWidget);
      expect(row(tester, 'Avec heure et durée'), contains('07:30'));
      expect(tester.takeException(), isNull);
    });

    testWidgets('cartes mobile : heure et durée dans la ligne de détail', (tester) async {
      setSize(tester, const Size(400, 1600));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(child: TaskCardList(tasks: tasks)),
          ),
        ),
      );
      expect(find.textContaining('à 07:30 · durée estimée 45 min · priorité normale'), findsOneWidget);
      expect(find.textContaining('à 14:05 · priorité normale'), findsOneWidget);
      expect(find.textContaining('Prévue le 3 nov. 2026 · durée estimée 90 min · priorité normale'), findsOneWidget);
      // Ancienne tâche et champs invalides : ligne identique à l’affichage d’avant.
      expect(find.textContaining('Prévue le 4 nov. 2026 · priorité normale'), findsOneWidget);
      expect(find.textContaining('Prévue le 5 nov. 2026 · priorité normale'), findsOneWidget);
      expect(find.text('Champs invalides'), findsOneWidget, reason: 'tâche non perdue');
      expect(find.textContaining('bad'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('cartes mobile en vue consolidée : ferme puis heure et durée', (tester) async {
      setSize(tester, const Size(400, 900));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: TaskCardList(tasks: tasks.take(1).toList(), farmLabel: (_) => 'Site fictif'),
            ),
          ),
        ),
      );
      expect(find.textContaining('Site fictif · Prévue le 1 nov. 2026 à 07:30 · durée estimée 45 min'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
