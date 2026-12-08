import 'dart:async';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:fianakams/core/api/json_source.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/features/farms/domain/farm.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:fianakams/features/organization/domain/organization.dart';
import 'package:fianakams/features/organization/presentation/organization_providers.dart';
import 'package:fianakams/features/tasks/data/fictitious_photo.dart';
import 'package:fianakams/features/tasks/data/task_report_drafts_repository.dart';
import 'package:fianakams/features/tasks/data/tasks_repository.dart';
import 'package:fianakams/features/tasks/domain/task_item.dart';
import 'package:fianakams/features/tasks/domain/task_report_draft.dart';
import 'package:fianakams/features/tasks/presentation/task_report_draft_dialog.dart';
import 'package:fianakams/features/tasks/presentation/task_report_drafts_providers.dart';
import 'package:fianakams/features/tasks/presentation/tasks_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

// Toutes les données de ce fichier sont fictives.

const _orgA = '00000000-0000-4000-8000-000000000001';
const _orgB = '00000000-0000-4000-8000-000000000002';
const _farmA = '00000000-0000-4000-8000-000000001001';
const _farmB = '00000000-0000-4000-8000-000000001002';
const _employeeId = '00000000-0000-4000-8000-000000000103';
const _managerId = '00000000-0000-4000-8000-000000000104';

const _taskAssignedTodoId = '00000000-0000-4000-8000-000000000801';
const _taskAssignedInProgressId = '00000000-0000-4000-8000-000000000802';
const _taskOtherAssigneeId = '00000000-0000-4000-8000-000000000805';
const _taskSubmittedId = '00000000-0000-4000-8000-000000000808';

final _validJpegBytes = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x10]);

Map<String, dynamic> _taskJson({
  required String id,
  required String title,
  required String assigneeUserId,
  required String status,
  String organizationId = _orgA,
  String farmId = _farmA,
  String localDate = '2026-11-02',
}) => {
  'id': id,
  'organizationId': organizationId,
  'farmId': farmId,
  'activity': 'poultry',
  'title': title,
  'assigneeUserId': assigneeUserId,
  'localDate': localDate,
  'priority': 'normal',
  'status': status,
};

TaskItem _task({
  String id = _taskAssignedTodoId,
  String title = 'Ramasser les œufs',
  String assigneeUserId = _employeeId,
  String status = 'todo',
  String organizationId = _orgA,
}) => TaskItem.fromJson(
  _taskJson(id: id, title: title, assigneeUserId: assigneeUserId, status: status, organizationId: organizationId),
);

Map<String, dynamic> _farmEntry(String id, String name) => {
  'farm': {
    'id': id,
    'organizationId': _orgA,
    'name': name,
    'region': 'Région fictive',
    'commune': 'Commune fictive',
    'location': null,
    'timezone': 'UTC',
    'activities': ['poultry', 'crops'],
    'isFictitious': true,
  },
  'access': {
    'roles': ['employee'],
    'financeAccess': 'none',
    'viaOrganization': false,
  },
};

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

class _CustomPhotoPicker implements TaskPhotoPicker {
  _CustomPhotoPicker(this._photo);
  final PickedTaskPhoto? _photo;

  @override
  Future<PickedTaskPhoto?> pickPhoto({required TaskItem task, required int nextIndex}) async => _photo;
}

void main() {
  setUpAll(() => initializeDateFormatting('fr'));

  group('règles domaine du brouillon local de compte rendu', () {
    test('canEditTaskReportDraft : seule la personne assignée sur une tâche ouverte est autorisée', () {
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'todo'),
          currentUserId: _employeeId,
        ),
        isTrue,
      );
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'in_progress'),
          currentUserId: _employeeId,
        ),
        isTrue,
      );

      // Autre compte ou identité absente (mode connecté actuel).
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'todo'),
          currentUserId: _managerId,
        ),
        isFalse,
      );
      expect(canEditTaskReportDraft(task: _task(status: 'todo'), currentUserId: null), isFalse);
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'todo'),
          currentUserId: '',
        ),
        isFalse,
      );

      // Tâches déjà soumises, terminées ou annulées.
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'submitted'),
          currentUserId: _employeeId,
        ),
        isFalse,
      );
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'done'),
          currentUserId: _employeeId,
        ),
        isFalse,
      );
      expect(
        canEditTaskReportDraft(
          task: _task(status: 'cancelled'),
          currentUserId: _employeeId,
        ),
        isFalse,
      );
    });

    test('validatePendingPhoto : accepte PNG/JPEG valides, refuse signature falsifiée, vide, format et > 10 Mo', () {
      expect(validatePendingPhoto(fileName: 'photo-1.png', mimeType: 'image/png', bytes: fictitiousPngBytes), isNull);
      expect(validatePendingPhoto(fileName: 'photo-2.jpg', mimeType: 'image/jpeg', bytes: _validJpegBytes), isNull);
      expect(validatePendingPhoto(fileName: '   ', mimeType: 'image/png', bytes: fictitiousPngBytes), isNotNull);
      expect(validatePendingPhoto(fileName: 'vide.png', mimeType: 'image/png', bytes: Uint8List(0)), isNotNull);
      expect(
        validatePendingPhoto(fileName: 'doc.pdf', mimeType: 'application/pdf', bytes: fictitiousPngBytes),
        isNotNull,
      );
      expect(
        validatePendingPhoto(
          fileName: 'faux.png',
          mimeType: 'image/png',
          bytes: Uint8List.fromList([0x47, 0x49, 0x46, 0x38, 0x39, 0x61]),
        ),
        isNotNull,
      );
      expect(
        validatePendingPhoto(
          fileName: 'trop-lourd.jpg',
          mimeType: 'image/jpeg',
          bytes: Uint8List(taskReportMaxPhotoBytes + 1)..setAll(0, _validJpegBytes),
        ),
        isNotNull,
      );
    });

    test('validateTaskReportDraftInput : exige contenu, vérifie les limites Unicode et le plafond de photos', () {
      final now = DateTime.utc(2026, 11, 2, 10);
      PendingTaskPhoto photo(int i) => PendingTaskPhoto(
        id: 'p-$i',
        fileName: 'photo-$i.png',
        mimeType: 'image/png',
        sizeBytes: fictitiousPngBytes.length,
        bytes: fictitiousPngBytes,
        status: PendingPhotoStatus.pendingUpload,
        createdAt: now,
      );

      expect(validateTaskReportDraftInput(comment: '   ', photos: const []), contains('comment'));
      expect(validateTaskReportDraftInput(comment: '', photos: [photo(1)]), isEmpty);
      expect(validateTaskReportDraftInput(comment: '\u{1F331}' * 2000, photos: const []), isEmpty);
      expect(validateTaskReportDraftInput(comment: '\u{1F331}' * 2001, photos: const []), contains('comment'));
      expect(
        validateTaskReportDraftInput(comment: 'OK', quantityNote: 'q' * 201, photos: const []),
        contains('quantityNote'),
      );
      expect(
        validateTaskReportDraftInput(comment: 'OK', photos: [for (var i = 1; i <= 6; i++) photo(i)]),
        contains('photos'),
      );
    });
  });

  group('TaskReportDraftsRepository (persistance Drift locale)', () {
    late LocalDatabase database;
    late TaskReportDraftsRepository repository;
    final now = DateTime.utc(2026, 11, 2, 9);

    setUp(() {
      database = LocalDatabase(NativeDatabase.memory());
      repository = TaskReportDraftsRepository(database);
    });

    tearDown(() => database.close());

    test('enregistre, met à jour sans duplication et conserve le statut local non synchronisé', () async {
      final task = _task();
      final photo = repository.createPendingPhoto(
        fileName: 'photo-fictive-1.png',
        mimeType: 'image/png',
        bytes: fictitiousPngBytes,
        now: now,
      );

      final saved = await repository.saveDraft(
        task: task,
        userId: _employeeId,
        comment: 'Collecte terminée hors ligne.',
        quantityNote: '38 œufs',
        photos: [photo],
        now: now,
      );

      expect(saved.status, TaskReportLocalStatus.localDraft);
      expect(saved.photos, hasLength(1));
      expect(saved.photos.single.status, PendingPhotoStatus.pendingUpload);

      final updated = await repository.saveDraft(
        task: task,
        userId: _employeeId,
        comment: 'Collecte vérifiée.',
        quantityNote: '40 œufs',
        photos: [photo],
        now: now.add(const Duration(minutes: 15)),
      );

      expect(updated.id, saved.id);
      expect(updated.comment, 'Collecte vérifiée.');
      expect(updated.quantityNote, '40 œufs');

      final listed = await repository.listForScope(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA});
      expect(listed.keys, [_taskAssignedTodoId]);
      expect(listed[_taskAssignedTodoId]!.photos, hasLength(1));
    });

    test('cloisonne par compte et refuse toute écriture/suppression par un autre compte', () async {
      final task = _task();
      await repository.saveDraft(
        task: task,
        userId: _employeeId,
        comment: 'Brouillon privé employé',
        photos: const [],
        now: now,
      );

      // Le responsable ou une autre entreprise ne voit rien.
      expect(await repository.getForTask(task: task, userId: _managerId), isNull);
      expect(await repository.listForScope(organizationId: _orgA, userId: _managerId, farmIds: {_farmA}), isEmpty);
      expect(await repository.listForScope(organizationId: _orgB, userId: _employeeId, farmIds: {_farmA}), isEmpty);

      // Écriture et suppression refusées au responsable non assigné.
      await expectLater(
        repository.saveDraft(task: task, userId: _managerId, comment: 'Tentative', photos: const [], now: now),
        throwsA(isA<PermissionFailure>()),
      );
      await expectLater(repository.deleteDraft(task: task, userId: _managerId), throwsA(isA<PermissionFailure>()));

      // Le brouillon de l'employé est intact.
      expect((await repository.getForTask(task: task, userId: _employeeId))?.comment, 'Brouillon privé employé');
    });

    test('refuse une tâche déjà soumise, terminée ou annulée', () async {
      for (final status in ['submitted', 'done', 'cancelled']) {
        await expectLater(
          repository.saveDraft(
            task: _task(status: status),
            userId: _employeeId,
            comment: 'Refusé',
            photos: const [],
            now: now,
          ),
          throwsA(isA<PermissionFailure>()),
        );
      }
    });
  });

  group('taskCurrentUserIdProvider selon le mode', () {
    test('suit demoUserProvider en mode local / local-api et retourne null en mode remote', () {
      for (final config in [
        const AppConfig.local(),
        AppConfig.resolve(rawMode: 'local-api', rawApiBaseUrl: '', isRelease: false),
      ]) {
        final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(config)]);
        addTearDown(container.dispose);
        expect(container.read(taskCurrentUserIdProvider), demoUserId);
        container.read(demoUserProvider.notifier).select(_employeeId);
        expect(container.read(taskCurrentUserIdProvider), _employeeId);
      }

      final remote = AppConfig.resolve(
        rawMode: 'remote',
        rawApiBaseUrl: 'https://api.example.invalid',
        isRelease: true,
      );
      final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(remote)]);
      addTearDown(container.dispose);
      expect(container.read(taskCurrentUserIdProvider), isNull);
    });
  });

  group('écran Tâches : brouillon local et photo fictive hors connexion', () {
    final tasksJson = [
      _taskJson(
        id: _taskAssignedTodoId,
        title: 'Ramasser les œufs',
        assigneeUserId: _employeeId,
        status: 'todo',
        localDate: '2026-11-02',
      ),
      _taskJson(
        id: _taskAssignedInProgressId,
        title: 'Désherber la parcelle Nord',
        assigneeUserId: _employeeId,
        status: 'in_progress',
        localDate: '2026-11-01',
      ),
      _taskJson(
        id: _taskOtherAssigneeId,
        title: 'Épandre l’engrais sur la parcelle Sud',
        assigneeUserId: _managerId,
        status: 'todo',
        localDate: '2026-11-03',
      ),
      _taskJson(
        id: _taskSubmittedId,
        title: 'Peser les porcs',
        assigneeUserId: _employeeId,
        status: 'submitted',
        localDate: '2026-11-04',
      ),
    ];

    Future<({ProviderContainer container, _RecordingSource source, LocalDatabase database})> pumpTasks(
      WidgetTester tester, {
      required Size size,
      AppConfig config = const AppConfig.local(),
      String initialUserId = _employeeId,
      LocalDatabase? existingDb,
      TaskPhotoPicker? photoPicker,
    }) async {
      final source = _RecordingSource(tasksJson);
      final database = existingDb ?? LocalDatabase(NativeDatabase.memory());
      if (existingDb == null) addTearDown(database.close);
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(config),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            if (photoPicker != null) taskPhotoPickerProvider.overrideWithValue(photoPicker),
            currentOrganizationProvider.overrideWith(
              (ref) async => MyOrganization.fromJson({
                'organization': {
                  'id': _orgA,
                  'name': 'Entreprise fictive',
                  'currencyCode': 'XTS',
                  'currencyDecimals': 2,
                  'timezone': 'UTC',
                  'isFictitious': true,
                },
                'roles': ['employee'],
              }),
            ),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme Hautes Terres')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(TasksRepository(source)),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(initialUserId);
      await tester.pumpAndSettle();
      return (container: container, source: source, database: database);
    }

    for (final (label, size) in [('desktop', const Size(1400, 900)), ('mobile', const Size(400, 1200))]) {
      testWidgets('$label : saisir brouillon + photo fictive, persister, isoler par compte, sans « synchronisé »', (
        tester,
      ) async {
        final ctx = await pumpTasks(tester, size: size);
        final requestsBefore = List<String>.of(ctx.source.requests);

        // Bouton disponible uniquement sur les tâches ouvertes assignées à _employeeId.
        expect(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')), findsOneWidget);
        expect(find.byKey(const Key('task-report-open-$_taskAssignedInProgressId')), findsOneWidget);
        expect(find.byKey(const Key('task-report-open-$_taskOtherAssigneeId')), findsNothing);
        expect(find.byKey(const Key('task-report-open-$_taskSubmittedId')), findsNothing);

        // Ouvre le brouillon de la tâche assignée.
        final openButton = find.byKey(const Key('task-report-open-$_taskAssignedTodoId'));
        await tester.ensureVisible(openButton);
        await tester.pumpAndSettle();
        await tester.tap(openButton);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-report-draft-dialog')), findsOneWidget);
        expect(find.text('Brouillon local · sur appareil, non envoyé'), findsOneWidget);
        expect(find.textContaining('Synchronisé'), findsNothing);
        expect(find.textContaining('En attente d’envoi'), findsNothing);

        // Saisie du compte rendu, de la quantité et ajout d'une photo fictive.
        await tester.enterText(
          find.byKey(const Key('task-report-comment-field')),
          'Ramassage complet effectué hors connexion.',
        );
        await tester.enterText(find.byKey(const Key('task-report-quantity-field')), '42 œufs');
        await tester.tap(find.byKey(const Key('task-report-add-photo')));
        await tester.pumpAndSettle();
        expect(find.text('photo-fictive-1.png'), findsOneWidget);
        expect(find.text('Photo fictive · sur appareil, non envoyée'), findsOneWidget);

        // Enregistrement local dans Drift.
        await tester.tap(find.byKey(const Key('task-report-save')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);

        // Repère explicite sur la tâche, jamais « synchronisé », aucun appel réseau.
        expect(find.byKey(const Key('task-report-badge-$_taskAssignedTodoId')), findsOneWidget);
        expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsOneWidget);
        expect(find.textContaining('Synchronisé'), findsNothing);
        expect(find.textContaining('En attente d’envoi'), findsNothing);
        expect(ctx.source.requests, requestsBefore);

        // Changement de compte vers le responsable : le brouillon de l'employé disparaît.
        ctx.container.read(demoUserProvider.notifier).select(_managerId);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-report-badge-$_taskAssignedTodoId')), findsNothing);
        expect(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')), findsNothing);
        expect(find.byKey(const Key('task-report-open-$_taskOtherAssigneeId')), findsOneWidget);

        // Retour sur le compte employé : le brouillon et la photo en attente sont toujours là.
        ctx.container.read(demoUserProvider.notifier).select(_employeeId);
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-report-badge-$_taskAssignedTodoId')), findsOneWidget);

        // Réouverture : les valeurs enregistrées sont rechargées ; suppression propre.
        await tester.ensureVisible(openButton);
        await tester.pumpAndSettle();
        await tester.tap(openButton);
        await tester.pumpAndSettle();
        expect(
          tester.widget<TextField>(find.byKey(const Key('task-report-comment-field'))).controller!.text,
          'Ramassage complet effectué hors connexion.',
        );
        expect(
          tester.widget<TextField>(find.byKey(const Key('task-report-quantity-field'))).controller!.text,
          '42 œufs',
        );
        expect(find.text('photo-fictive-1.png'), findsOneWidget);

        await tester.tap(find.byKey(const Key('task-report-delete')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('task-report-badge-$_taskAssignedTodoId')), findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('validation UI : refuse brouillon vide et photo à signature invalide', (tester) async {
      final invalidPicker = _CustomPhotoPicker(
        PickedTaskPhoto(
          fileName: 'corrompue.png',
          mimeType: 'image/png',
          bytes: Uint8List.fromList([0x01, 0x02, 0x03]),
        ),
      );
      final ctx = await pumpTasks(tester, size: const Size(1280, 900), photoPicker: invalidPicker);

      final openButton = find.byKey(const Key('task-report-open-$_taskAssignedTodoId'));
      await tester.ensureVisible(openButton);
      await tester.pumpAndSettle();
      await tester.tap(openButton);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-report-save')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-error')), findsOneWidget);

      await tester.tap(find.byKey(const Key('task-report-add-photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-error')), findsOneWidget);
      expect(find.text('corrompue.png'), findsNothing);

      // Rien n'a été écrit en base.
      expect(
        await ctx.database.listTaskReportDraftRows(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA}),
        isEmpty,
      );
    });

    testWidgets('mode remote : aucun bouton de brouillon fictif n’est exposé', (tester) async {
      final remoteConfig = AppConfig.resolve(
        rawMode: 'remote',
        rawApiBaseUrl: 'https://api.example.invalid',
        isRelease: true,
      );
      await pumpTasks(tester, size: const Size(1280, 900), config: remoteConfig);
      expect(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')), findsNothing);
      expect(find.byKey(const Key('task-report-open-$_taskAssignedInProgressId')), findsNothing);
      expect(find.text('Compte rendu'), findsNothing);
    });

    testWidgets('téléphone étroit (320px) : aucun débordement dans la liste ni le dialogue', (tester) async {
      await pumpTasks(tester, size: const Size(320, 1200));
      final openButton = find.byKey(const Key('task-report-open-$_taskAssignedTodoId'));
      await tester.ensureVisible(openButton);
      await tester.pumpAndSettle();
      await tester.tap(openButton);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-report-add-photo')));
      await tester.pumpAndSettle();
      expect(find.text('photo-fictive-1.png'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('cloisonnement strict : transitions async, réutilisation d’ID et dialogue ouvert', () {
    MyOrganization orgJson(String id) => MyOrganization.fromJson({
      'organization': {
        'id': id,
        'name': 'Entreprise $id',
        'currencyCode': 'XTS',
        'currencyDecimals': 2,
        'timezone': 'UTC',
        'isFictitious': true,
      },
      'roles': ['employee'],
    });

    TaskReportDraft foreignDraft({
      required String organizationId,
      required String farmId,
      required String taskId,
      required String userId,
    }) {
      final now = DateTime.utc(2026, 11, 2, 10);
      return TaskReportDraft(
        id: 'draft-foreign',
        organizationId: organizationId,
        farmId: farmId,
        taskId: taskId,
        userId: userId,
        comment: 'Secret ancien périmètre',
        quantityNote: '999 unités',
        status: TaskReportLocalStatus.localDraft,
        photos: [
          PendingTaskPhoto(
            id: 'photo-foreign',
            fileName: 'photo-secret.png',
            mimeType: 'image/png',
            sizeBytes: fictitiousPngBytes.length,
            bytes: fictitiousPngBytes,
            status: PendingPhotoStatus.pendingUpload,
            createdAt: now,
          ),
        ],
        createdAt: now,
        updatedAt: now,
      );
    }

    testWidgets('pendant un rechargement async après changement de profil, aucun ancien brouillon n’est affiché', (
      tester,
    ) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final gate = Completer<Map<String, TaskReportDraft>>();
      final oldDraft = foreignDraft(
        organizationId: _orgA,
        farmId: _farmA,
        taskId: _taskAssignedTodoId,
        userId: _employeeId,
      );
      var callCount = 0;

      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(_orgA)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme Hautes Terres')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(
              TasksRepository(
                _RecordingSource([
                  _taskJson(
                    id: _taskAssignedTodoId,
                    title: 'Ramasser les œufs',
                    assigneeUserId: _employeeId,
                    status: 'todo',
                  ),
                ]),
              ),
            ),
            taskReportDraftsProvider.overrideWith((ref) {
              ref.watch(taskCurrentUserIdProvider);
              callCount++;
              if (callCount == 1) return Future.value({_taskAssignedTodoId: oldDraft});
              // Simule un rechargement en cours où AsyncValue retient l'ancienne valeur (.value).
              return gate.future;
            }),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      await tester.pumpAndSettle();

      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await tester.pump();

      // Pendant que le rechargement async est en attente, aucun ancien badge ni bouton actif ne fuit.
      expect(find.byKey(const Key('task-report-badge-$_taskAssignedTodoId')), findsNothing);
      expect(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')), findsNothing);

      gate.complete(const {});
      await tester.pumpAndSettle();
    });

    testWidgets('réutilisation d’un même taskId entre périmètres : aucun affichage ni import d’octets', (tester) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      // Même taskId mais appartenant à une autre entreprise (_orgB) et une autre ferme (_farmB).
      final reusedIdOtherOrg = foreignDraft(
        organizationId: _orgB,
        farmId: _farmA,
        taskId: _taskAssignedTodoId,
        userId: _employeeId,
      );
      final reusedIdOtherFarm = foreignDraft(
        organizationId: _orgA,
        farmId: _farmB,
        taskId: _taskAssignedTodoId,
        userId: _employeeId,
      );
      final reusedIdOtherUser = foreignDraft(
        organizationId: _orgA,
        farmId: _farmA,
        taskId: _taskAssignedTodoId,
        userId: _managerId,
      );
      final activeTask = _task(id: _taskAssignedTodoId, assigneeUserId: _employeeId, organizationId: _orgA);

      for (final foreign in [reusedIdOtherOrg, reusedIdOtherFarm, reusedIdOtherUser]) {
        expect(foreign.matchesScope(task: activeTask, userId: _employeeId), isFalse);
        expect(
          filterDraftsForScope(
            {_taskAssignedTodoId: foreign},
            organizationId: _orgA,
            userId: _employeeId,
            farmIds: {_farmA},
          ),
          isEmpty,
        );
      }

      // Même si un appelant passe un initialDraft d'un autre périmètre à showTaskReportDraftDialog,
      // ni le commentaire ni la photo de cet ancien brouillon ne sont importés.
      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(_orgA)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme Hautes Terres')],
                'canConsolidate': false,
              }),
            ),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => ElevatedButton(
                onPressed: () => showTaskReportDraftDialog(
                  context,
                  task: activeTask,
                  userId: _employeeId,
                  initialDraft: reusedIdOtherOrg,
                ),
                child: const Text('Ouvrir'),
              ),
            ),
          ),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.text('Ouvrir')));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await container.read(currentOrganizationProvider.future);
      await container.read(farmScopeProvider.future);
      await tester.pumpAndSettle();

      await tester.tap(find.text('Ouvrir'));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-draft-dialog')), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('task-report-comment-field'))).controller!.text, isEmpty);
      expect(find.text('photo-secret.png'), findsNothing);
      expect(find.byKey(const Key('task-report-delete')), findsNothing);
    });

    testWidgets('dialogue ouvert : un changement de profil ferme le dialogue et n’écrit rien en base', (tester) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(_orgA)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme Hautes Terres')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(
              TasksRepository(
                _RecordingSource([
                  _taskJson(
                    id: _taskAssignedTodoId,
                    title: 'Ramasser les œufs',
                    assigneeUserId: _employeeId,
                    status: 'todo',
                  ),
                ]),
              ),
            ),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('task-report-comment-field')), 'Texte en cours');
      await tester.tap(find.byKey(const Key('task-report-add-photo')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-draft-dialog')), findsOneWidget);

      // Changement de profil alors que le dialogue est encore ouvert.
      container.read(demoUserProvider.notifier).select(_managerId);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA}),
        isEmpty,
      );
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgA, userId: _managerId, farmIds: {_farmA}),
        isEmpty,
      );
    });

    testWidgets('dialogue ouvert : un changement de ferme ferme le dialogue et n’écrit rien', (tester) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(_orgA)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme A'), _farmEntry(_farmB, 'Ferme B')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(
              TasksRepository(
                _RecordingSource([
                  _taskJson(
                    id: _taskAssignedTodoId,
                    title: 'Ramasser les œufs',
                    assigneeUserId: _employeeId,
                    status: 'todo',
                    farmId: _farmA,
                  ),
                ]),
              ),
            ),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-draft-dialog')), findsOneWidget);

      // Changement de ferme vers Ferme B pendant que le dialogue de Ferme A est ouvert.
      container.read(farmSelectionProvider.notifier).select(_farmB);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA, _farmB}),
        isEmpty,
      );
    });

    testWidgets('dialogue ouvert : un changement d’entreprise ferme le dialogue et n’écrit rien', (tester) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final activeOrgId = ValueNotifier<String>(_orgA);
      addTearDown(activeOrgId.dispose);
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(activeOrgId.value)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme A')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(
              TasksRepository(
                _RecordingSource([
                  _taskJson(
                    id: _taskAssignedTodoId,
                    title: 'Ramasser les œufs',
                    assigneeUserId: _employeeId,
                    status: 'todo',
                  ),
                ]),
              ),
            ),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-report-draft-dialog')), findsOneWidget);

      // Changement d'entreprise pendant que le dialogue est ouvert.
      activeOrgId.value = _orgB;
      container.invalidate(currentOrganizationProvider);
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA}),
        isEmpty,
      );
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgB, userId: _employeeId, farmIds: {_farmA}),
        isEmpty,
      );
    });

    testWidgets('changement de profil pendant pickPhoto asynchrone : aucun import ni écriture', (tester) async {
      final database = LocalDatabase(NativeDatabase.memory());
      addTearDown(database.close);
      final photoGate = Completer<PickedTaskPhoto?>();
      tester.view.physicalSize = const Size(400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          retry: (retryCount, error) => null,
          overrides: [
            appConfigProvider.overrideWithValue(const AppConfig.local()),
            localLatencyProvider.overrideWithValue(Duration.zero),
            localDatabaseProvider.overrideWithValue(database),
            clockProvider.overrideWithValue(() => DateTime.utc(2026, 11, 2, 10)),
            taskPhotoPickerProvider.overrideWithValue(_AsyncPhotoPicker(photoGate.future)),
            currentOrganizationProvider.overrideWith((ref) async => orgJson(_orgA)),
            myFarmsProvider.overrideWith(
              (ref) async => FarmDirectory.fromJson({
                'items': [_farmEntry(_farmA, 'Ferme A')],
                'canConsolidate': false,
              }),
            ),
            tasksRepositoryProvider.overrideWithValue(
              TasksRepository(
                _RecordingSource([
                  _taskJson(
                    id: _taskAssignedTodoId,
                    title: 'Ramasser les œufs',
                    assigneeUserId: _employeeId,
                    status: 'todo',
                  ),
                ]),
              ),
            ),
          ],
          child: const MaterialApp(home: TasksScreen()),
        ),
      );
      final container = ProviderScope.containerOf(tester.element(find.byType(TasksScreen)));
      container.read(demoUserProvider.notifier).select(_employeeId);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('task-report-open-$_taskAssignedTodoId')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-report-add-photo')));
      await tester.pump();

      // Changement de profil pendant que pickPhoto est en cours.
      container.read(demoUserProvider.notifier).select(_managerId);
      photoGate.complete(
        PickedTaskPhoto(fileName: 'photo-tardive.png', mimeType: 'image/png', bytes: fictitiousPngBytes),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('task-report-draft-dialog')), findsNothing);
      expect(find.text('photo-tardive.png'), findsNothing);
      expect(
        await database.listTaskReportDraftRows(organizationId: _orgA, userId: _employeeId, farmIds: {_farmA}),
        isEmpty,
      );
    });
  });
}

class _AsyncPhotoPicker implements TaskPhotoPicker {
  _AsyncPhotoPicker(this._future);
  final Future<PickedTaskPhoto?> _future;

  @override
  Future<PickedTaskPhoto?> pickPhoto({required TaskItem task, required int nextIndex}) => _future;
}
