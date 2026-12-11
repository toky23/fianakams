import 'package:fianakams/app/app.dart';
import 'package:fianakams/app/shell.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/errors/app_failure.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/features/notifications/data/notifications_repository.dart';
import 'package:fianakams/features/notifications/domain/app_notification.dart';
import 'package:fianakams/features/notifications/domain/notification_read_filter.dart';
import 'package:fianakams/features/notifications/presentation/notifications_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../support/fixtures.dart';

const phone = Size(400, 800);
const desktop = Size(1280, 900);

AppNotification notification(String suffix, {required bool read, String? title}) => AppNotification(
  id: demoId('9$suffix'),
  organizationId: orgA,
  farmId: farmHt,
  recipientUserId: adminA,
  title: title ?? 'Notification fictive $suffix',
  createdAt: DateTime.utc(2026, 11, 2, 12).subtract(Duration(hours: int.parse(suffix))),
  read: read,
);

/// Ordre volontairement mêlé : lue et non lue alternent, la plus récente d'abord.
final mixed = [
  notification('1', read: false),
  notification('2', read: true),
  notification('3', read: false),
  notification('4', read: true),
];

/// Dépôt simulé : compte les appels et ne contacte aucun serveur.
class FakeNotificationsRepository implements NotificationsRepository {
  FakeNotificationsRepository(this.results);

  /// Résultat de chaque appel successif ; le dernier est répété.
  final List<Object> results;
  int calls = 0;

  @override
  Future<List<AppNotification>> listNotifications(String organizationId) async {
    final result = results[calls < results.length ? calls : results.length - 1];
    calls++;
    if (result is AppFailure) throw result;
    return result as List<AppNotification>;
  }

  @override
  Future<AppNotification?> markAsRead({required String organizationId, required String notificationId}) async => null;
}

Future<ProviderContainer> pumpNotifications(
  WidgetTester tester,
  FakeNotificationsRepository repository, {
  required Size size,
}) async {
  await initializeDateFormatting('fr');
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        appConfigProvider.overrideWithValue(const AppConfig.local()),
        localLatencyProvider.overrideWithValue(Duration.zero),
        fixtureDataProvider.overrideWith((ref) async => testFixtures),
        clockProvider.overrideWithValue(() => fixedNow),
        notificationsRepositoryProvider.overrideWithValue(repository),
      ],
      child: const FianakamsApp(),
    ),
  );
  await tester.pumpAndSettle();
  if (size == phone) {
    await tester.tap(find.text('Plus'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, 'Notifications'));
  } else {
    await tester.tap(find.descendant(of: find.byType(SideMenu), matching: find.text('Notifications')));
  }
  await tester.pumpAndSettle();
  return ProviderScope.containerOf(tester.element(find.byType(FianakamsApp)));
}

Future<void> choose(WidgetTester tester, NotificationReadFilter filter) async {
  await tester.tap(find.byKey(Key('notifications-filter-${filter.name}')));
  await tester.pumpAndSettle();
}

/// Titres affichés dans la liste, de haut en bas.
List<String> shownTitles(WidgetTester tester) {
  final tiles = find.byType(ListTile).evaluate().map((e) => e.widget as ListTile).toList();
  final withTitle = tiles.where((t) => t.title is Text && ((t.title! as Text).data ?? '').startsWith('Notification'));
  return [for (final t in withTitle) (t.title! as Text).data!];
}

String unreadTooltip(int count) => 'Notifications ($count non lues)';

void main() {
  group('NotificationReadFilter', () {
    test('trois choix dans l’ordre Toutes, Non lues, Lues', () {
      expect(NotificationReadFilter.values.map((f) => f.label), ['Toutes', 'Non lues', 'Lues']);
    });

    test('filtre sans changer l’ordre reçu ni la liste d’origine', () {
      String ids(List<AppNotification> list) => list.map((n) => n.title.split(' ').last).join();
      expect(ids(NotificationReadFilter.all.apply(mixed)), '1234');
      expect(ids(NotificationReadFilter.unread.apply(mixed)), '13');
      expect(ids(NotificationReadFilter.read.apply(mixed)), '24');
      expect(mixed, hasLength(4));
    });

    test('« Toutes » renvoie la même liste, sans copie', () {
      expect(identical(NotificationReadFilter.all.apply(mixed), mixed), isTrue);
    });

    test('une liste vide reste vide quel que soit le filtre', () {
      for (final filter in NotificationReadFilter.values) {
        expect(filter.apply(const []), isEmpty);
      }
    });
  });

  for (final (name, size) in [('mobile', phone), ('desktop', desktop)]) {
    group('écran Notifications ($name)', () {
      testWidgets('affiche Toutes par défaut avec toute la liste dans l’ordre reçu', (tester) async {
        await pumpNotifications(tester, FakeNotificationsRepository([mixed]), size: size);
        final control = tester.widget<SegmentedButton<NotificationReadFilter>>(
          find.byKey(const Key('notifications-read-filter')),
        );
        expect(control.selected, {NotificationReadFilter.all});
        for (final label in ['Toutes', 'Non lues', 'Lues']) {
          expect(find.text(label), findsOneWidget);
        }
        expect(shownTitles(tester), [for (final n in mixed) n.title]);
      });

      testWidgets('Non lues puis Lues filtrent la liste sans appel supplémentaire ni changement du badge', (
        tester,
      ) async {
        final repository = FakeNotificationsRepository([mixed]);
        final container = await pumpNotifications(tester, repository, size: size);
        expect(repository.calls, 1);
        expect(find.byTooltip(unreadTooltip(2)), findsWidgets);

        await choose(tester, NotificationReadFilter.unread);
        expect(shownTitles(tester), [mixed[0].title, mixed[2].title]);
        expect(find.text('Lue'), findsNothing);
        expect(find.text('Non lue'), findsNWidgets(2));

        await choose(tester, NotificationReadFilter.read);
        expect(shownTitles(tester), [mixed[1].title, mixed[3].title]);
        expect(find.text('Non lue'), findsNothing);
        expect(find.text('Lue'), findsNWidgets(2));

        await choose(tester, NotificationReadFilter.all);
        expect(shownTitles(tester), [for (final n in mixed) n.title]);

        expect(repository.calls, 1, reason: 'aucun appel API supplémentaire');
        expect(container.read(unreadNotificationCountProvider), 2);
        expect(find.byTooltip(unreadTooltip(2)), findsWidgets);
        expect(container.read(notificationsProvider).requireValue, hasLength(4), reason: 'liste du provider intacte');
      });

      testWidgets('filtre sans résultat : message distinct et retour simple à Toutes', (tester) async {
        final allRead = [notification('1', read: true), notification('2', read: true)];
        await pumpNotifications(tester, FakeNotificationsRepository([allRead]), size: size);

        await choose(tester, NotificationReadFilter.unread);
        expect(find.text('Aucune notification non lue'), findsOneWidget);
        expect(find.text('Aucune notification'), findsNothing);
        expect(find.byKey(const Key('notifications-filter-empty')), findsOneWidget);
        expect(shownTitles(tester), isEmpty);
        expect(
          find.byKey(const Key('notifications-read-filter')),
          findsOneWidget,
          reason: 'le filtre reste utilisable',
        );

        await tester.tap(find.byKey(const Key('notifications-filter-reset')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('notifications-filter-empty')), findsNothing);
        expect(shownTitles(tester), [for (final n in allRead) n.title]);
        expect(
          tester
              .widget<SegmentedButton<NotificationReadFilter>>(find.byKey(const Key('notifications-read-filter')))
              .selected,
          {NotificationReadFilter.all},
        );
      });

      testWidgets('Lues sans notification lue : message dédié, retour via le segment Toutes', (tester) async {
        final allUnread = [notification('1', read: false)];
        await pumpNotifications(tester, FakeNotificationsRepository([allUnread]), size: size);
        await choose(tester, NotificationReadFilter.read);
        expect(find.text('Aucune notification lue'), findsOneWidget);
        await choose(tester, NotificationReadFilter.all);
        expect(shownTitles(tester), [allUnread.single.title]);
      });

      testWidgets('aucune notification : état vide d’origine, sans filtre ni message de filtre', (tester) async {
        final repository = FakeNotificationsRepository([const <AppNotification>[]]);
        await pumpNotifications(tester, repository, size: size);
        expect(find.text('Aucune notification'), findsOneWidget);
        expect(find.byKey(const Key('notifications-read-filter')), findsNothing);
        expect(find.byKey(const Key('notifications-filter-empty')), findsNothing);
        expect(find.byTooltip('Notifications'), findsWidgets, reason: 'aucun badge');
      });

      testWidgets('erreur puis relance : le filtre n’apparaît qu’avec les données, un seul appel par relance', (
        tester,
      ) async {
        final repository = FakeNotificationsRepository([const NetworkFailure(), mixed]);
        await pumpNotifications(tester, repository, size: size);
        expect(repository.calls, 1);
        expect(find.text('Connexion impossible'), findsOneWidget);
        expect(find.byKey(const Key('notifications-read-filter')), findsNothing);

        await tester.tap(find.text('Réessayer'));
        await tester.pumpAndSettle();
        expect(repository.calls, 2);
        expect(find.text('Connexion impossible'), findsNothing);
        expect(shownTitles(tester), [for (final n in mixed) n.title]);
        expect(find.byTooltip(unreadTooltip(2)), findsWidgets);

        await choose(tester, NotificationReadFilter.unread);
        expect(repository.calls, 2);
      });

      testWidgets('le filtre n’est pas conservé après redémarrage de l’application', (tester) async {
        await pumpNotifications(tester, FakeNotificationsRepository([mixed]), size: size);
        await choose(tester, NotificationReadFilter.unread);
        expect(shownTitles(tester), hasLength(2));

        await tester.pumpWidget(const SizedBox());
        await pumpNotifications(tester, FakeNotificationsRepository([mixed]), size: size);
        expect(shownTitles(tester), hasLength(4));
        expect(
          tester
              .widget<SegmentedButton<NotificationReadFilter>>(find.byKey(const Key('notifications-read-filter')))
              .selected,
          {NotificationReadFilter.all},
        );
      });
    });
  }
}
