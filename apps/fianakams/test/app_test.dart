import 'package:drift/native.dart';
import 'package:fianakams/app/app.dart';
import 'package:fianakams/app/shell.dart';
import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/domain/local_time.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/core/local/fixture_data.dart';
import 'package:fianakams/core/storage/local_database.dart';
import 'package:fianakams/core/ui/formatters.dart';
import 'package:fianakams/features/farms/presentation/farm_providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'support/fixtures.dart';

const phone = Size(400, 800);
const tablet = Size(800, 1000);
const desktop = Size(1280, 900);

Future<ProviderContainer> pumpApp(
  WidgetTester tester, {
  AppConfig config = const AppConfig.local(),
  Size size = phone,
  String? userId,
}) async {
  await initializeDateFormatting('fr');
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    ProviderScope(
      retry: (retryCount, error) => null,
      overrides: [
        appConfigProvider.overrideWithValue(config),
        localDatabaseProvider.overrideWith((ref) {
          final database = LocalDatabase(NativeDatabase.memory());
          ref.onDispose(database.close);
          return database;
        }),
        localLatencyProvider.overrideWithValue(Duration.zero),
        fixtureDataProvider.overrideWith((ref) async => testFixtures),
        clockProvider.overrideWithValue(() => fixedNow),
      ],
      child: const FianakamsApp(),
    ),
  );
  await tester.pumpAndSettle();
  final container = ProviderScope.containerOf(tester.element(find.byType(FianakamsApp)));
  if (userId != null) {
    container.read(demoUserProvider.notifier).select(userId);
    await tester.pumpAndSettle();
  }
  return container;
}

Future<void> openFromMore(WidgetTester tester, String label) async {
  await tester.tap(find.text('Plus'));
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, label));
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, String label) async {
  await tester.tap(find.descendant(of: find.byType(SideMenu), matching: find.text(label)));
  await tester.pumpAndSettle();
}

Future<void> chooseFarm(WidgetTester tester, String label) async {
  await tester.tap(find.byKey(const Key('farm-selector')).first);
  await tester.pumpAndSettle();
  await tester.tap(find.widgetWithText(ListTile, label).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('le mode local affiche un bandeau, le profil et la première ferme accessible', (tester) async {
    await pumpApp(tester);
    expect(find.textContaining('Mode local — données fictives'), findsOneWidget);
    expect(find.textContaining('profil Administratrice'), findsOneWidget);
    expect(find.text('Tableau de bord'), findsOneWidget);
    expect(find.text('Ferme Côte Est (démo)'), findsWidgets);
    expect(find.text('Fictive'), findsOneWidget);
    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.byType(SideMenu), findsNothing);
  });

  testWidgets('le tableau de bord suit la ferme choisie et nomme la marge sans la calculer', (tester) async {
    final container = await pumpApp(tester, size: desktop);
    expect(find.text('Marge de gestion simplifiée'), findsOneWidget);
    expect(find.textContaining('Pas un bénéfice comptable'), findsOneWidget);
    expect(find.text('Peser les porcs'), findsWidgets);
    expect(find.text('Ramasser les œufs'), findsNothing);
    expect(find.text('10,25 ha'), findsOneWidget, reason: 'terrains Côte Est 8,75 + 1,5 ha');

    await chooseFarm(tester, 'Ferme Hautes Terres (démo)');
    expect(container.read(farmScopeProvider).requireValue.label, 'Ferme Hautes Terres (démo)');
    expect(find.text('Ramasser les œufs'), findsWidgets);
    expect(find.text('Peser les porcs'), findsNothing);
    expect(find.text('13,3 ha'), findsOneWidget);
    expect(find.text('Tâche de l’autre entreprise'), findsNothing);
  });

  testWidgets('« Toutes les fermes » liste les sites inclus et compte chaque élément une fois', (tester) async {
    await pumpApp(tester, size: desktop);
    await chooseFarm(tester, 'Toutes les fermes');
    expect(find.textContaining('Vue consolidée de vos fermes accessibles'), findsOneWidget);
    expect(find.text('26,55 ha'), findsOneWidget);
    await goTo(tester, 'Tâches');
    expect(find.text('Ferme'), findsOneWidget, reason: 'colonne ferme en vue consolidée');
    for (final title in ['Ramasser les œufs', 'Peser les porcs', 'Nettoyer les abreuvoirs']) {
      expect(find.text(title), findsOneWidget);
    }
    expect(find.text('Tâche de l’autre entreprise'), findsNothing);
  });

  testWidgets('un employé ne voit que sa ferme, sans vue consolidée ni finances', (tester) async {
    await pumpApp(tester, size: desktop, userId: employeeHt);
    expect(find.text('Ferme Hautes Terres (démo)'), findsWidgets);
    await tester.tap(find.byKey(const Key('farm-selector')));
    await tester.pumpAndSettle();
    expect(find.text('Toutes les fermes'), findsNothing, reason: 'une seule ferme : sélecteur inactif');
    await goTo(tester, 'Tâches');
    expect(find.text('Ramasser les œufs'), findsOneWidget);
    expect(find.text('Peser les porcs'), findsNothing);
    await goTo(tester, 'Finances');
    expect(find.text('Finances non accessibles sur cette ferme'), findsOneWidget);
    expect(find.text('Caisse Hautes Terres (démo)'), findsNothing);
    expect(find.text('Caisse familiale partagée (démo)'), findsNothing);
  });

  testWidgets('la météo signale démonstration, péremption, absence et erreur', (tester) async {
    final container = await pumpApp(tester, size: desktop);
    expect(find.text('Météo extérieure'), findsOneWidget);
    expect(find.text('Périmée'), findsOneWidget, reason: 'copie Côte Est expirée');
    expect(find.textContaining('Prévision périmée'), findsOneWidget);
    expect(find.text('Suggestions à examiner'), findsNothing);

    final remote = find.widgetWithText(ChoiceChip, 'Rizière éloignée (exemple)');
    await tester.ensureVisible(remote);
    await tester.pumpAndSettle();
    await tester.tap(remote);
    await tester.pumpAndSettle();
    expect(find.text('Données de démonstration'), findsOneWidget);
    expect(find.textContaining('coordonnées du terrain'), findsOneWidget);
    expect(find.textContaining('UTC+3'), findsWidgets);

    await chooseFarm(tester, 'Ferme Hautes Terres (démo)');
    expect(find.text('Suggestions à examiner'), findsOneWidget);
    expect(find.text('À examiner'), findsNWidgets(2));
    expect(find.textContaining('intérieur du poulailler'), findsWidgets);
    final replan = tester.widget<ButtonStyleButton>(
      find.ancestor(of: find.text('Replanifier (bientôt)').first, matching: find.bySubtype<ButtonStyleButton>()),
    );
    expect(replan.onPressed, isNull, reason: 'aucune replanification sans validation humaine');

    container.read(localSimulationProvider.notifier).setWeatherFailure(true);
    await tester.pumpAndSettle();
    expect(find.text('Erreur du fournisseur'), findsOneWidget);

    container.read(localSimulationProvider.notifier).setWeatherFailure(false);
    await chooseFarm(tester, 'Ferme Sud-Ouest (démo)');
    expect(find.text('Coordonnées absentes'), findsOneWidget);
  });

  testWidgets('la navigation mène aux tâches, terrains et lots de la ferme', (tester) async {
    await pumpApp(tester, userId: employeeHt);
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Tâches')));
    await tester.pumpAndSettle();
    expect(find.text('Ramasser les œufs'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'parcelle');
    await tester.pumpAndSettle();
    expect(find.text('Ramasser les œufs'), findsNothing);

    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Exploitation')));
    await tester.pumpAndSettle();
    expect(find.text('Grand terrain (exemple)'), findsOneWidget);
    expect(find.textContaining('Reste 2,25 ha'), findsOneWidget);
    await tester.tap(find.text('Parcelles'));
    await tester.pumpAndSettle();
    expect(find.text('Parcelle Nord'), findsOneWidget);
    expect(find.text('Rizière Est'), findsNothing);
    await tester.tap(find.text('Lots d’animaux'));
    await tester.pumpAndSettle();
    expect(find.text('Pondeuses bâtiment 1'), findsOneWidget);
  });

  testWidgets('les finances séparent comptes de ferme et comptes partagés, sans solde', (tester) async {
    await pumpApp(tester, size: desktop);
    await chooseFarm(tester, 'Ferme Hautes Terres (démo)');
    await goTo(tester, 'Finances');
    expect(find.text('Caisse Hautes Terres (démo)'), findsOneWidget);
    expect(find.text('Caisse familiale partagée (démo)'), findsOneWidget);
    expect(find.text('Mobile money Côte Est (démo)'), findsNothing);
    expect(find.text('Partagé'), findsNWidgets(2));
    expect(find.textContaining('sans solde'), findsOneWidget);
  });

  testWidgets('les fermes montrent terrains, surfaces et équipe aux responsables', (tester) async {
    await pumpApp(tester, size: desktop, userId: managerHtCe);
    await goTo(tester, 'Fermes');
    expect(find.text('2 ferme(s) accessible(s)'), findsOneWidget);
    expect(find.text('Ferme Sud-Ouest (démo)'), findsNothing);
    expect(find.text('Employée Côte Est démo'), findsOneWidget);
    expect(find.textContaining('Total : 10,25 ha'), findsOneWidget);
  });

  testWidgets('acquisitions : liste filtrable et trois axes indépendants', (tester) async {
    await pumpApp(tester, size: desktop);
    await goTo(tester, 'Acquisitions foncières');
    expect(find.textContaining('ne certifie ni une procédure légale'), findsOneWidget);
    for (final name in [
      'Terrain voisin Hautes Terres (démo)',
      'Rizière éloignée Côte Est (démo)',
      'Parcelle en prospection, destination à définir (démo)',
    ]) {
      expect(find.text(name), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ferme non définie'));
    await tester.pumpAndSettle();
    expect(find.text('Terrain voisin Hautes Terres (démo)'), findsNothing);
    expect(find.text('Parcelle en prospection, destination à définir (démo)'), findsOneWidget);
    expect(find.text('Sans prix convenu'), findsOneWidget);
  });

  testWidgets('acquisitions : filtre d’échéance combiné aux filtres de destination et d’état', (tester) async {
    await pumpApp(tester, size: desktop);
    await goTo(tester, 'Acquisitions foncières');
    const prospection = 'Parcelle en prospection, destination à définir (démo)';
    const neighbour = 'Terrain voisin Hautes Terres (démo)';
    const rice = 'Rizière éloignée Côte Est (démo)';
    Finder due(String key) => find.byKey(Key('acquisition-due-filter-$key'));

    // Au 2 novembre 2026, chaque dossier démo a une étape ouverte échue.
    await tester.tap(due('overdue'));
    await tester.pumpAndSettle();
    for (final name in [neighbour, rice, prospection]) {
      expect(find.text(name), findsOneWidget);
    }

    await tester.tap(due('withDueDate'));
    await tester.pumpAndSettle();
    for (final name in [neighbour, rice, prospection]) {
      expect(find.text(name), findsOneWidget);
    }

    await tester.tap(due('withoutDueDate'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun dossier foncier'), findsOneWidget);
    for (final name in [neighbour, rice, prospection]) {
      expect(find.text(name), findsNothing);
    }

    // Les filtres existants restent actifs avec l'échéance.
    await tester.tap(due('withDueDate'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'Ferme non définie'));
    await tester.pumpAndSettle();
    expect(find.text(prospection), findsOneWidget);
    expect(find.text(neighbour), findsNothing);
    expect(find.text(rice), findsNothing);

    await tester.tap(due('withoutDueDate'));
    await tester.pumpAndSettle();
    expect(find.text('Aucun dossier foncier'), findsOneWidget);

    await tester.tap(due('all'));
    await tester.pumpAndSettle();
    expect(find.text(prospection), findsOneWidget);
    expect(find.text(neighbour), findsNothing);
  });

  group('acquisitions : filtre par responsable', () {
    const prospection = 'Parcelle en prospection, destination à définir (démo)';
    const neighbour = 'Terrain voisin Hautes Terres (démo)';
    const rice = 'Rizière éloignée Côte Est (démo)';
    const responsable = 'Responsable deux fermes démo';
    const dropdown = Key('acquisition-responsible-filter');
    Finder chip(String label) => find.widgetWithText(ChoiceChip, label);
    Finder due(String key) => find.byKey(Key('acquisition-due-filter-$key'));
    Finder entry(String label) => find.widgetWithText(MenuItemButton, label);

    Future<void> tap(WidgetTester tester, Finder finder) async {
      await tester.tap(finder);
      await tester.pumpAndSettle();
    }

    Future<void> pick(WidgetTester tester, String label) async {
      await tap(tester, find.byKey(dropdown));
      await tap(tester, entry(label).last);
    }

    /// Libellés proposés par la liste « Responsable » (ouverte puis refermée).
    Future<List<String>> offered(WidgetTester tester) async {
      await tap(tester, find.byKey(dropdown));
      final labels = <String>{
        for (final text in tester.widgetList<Text>(
          find.descendant(
            of: find.descendant(of: find.byKey(dropdown), matching: find.byType(MenuItemButton)),
            matching: find.byType(Text),
          ),
        ))
          ?text.data,
      }.toList();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      return labels;
    }

    void expectOnly(List<String> shown) {
      for (final name in [neighbour, rice, prospection]) {
        expect(find.text(name), shown.contains(name) ? findsOneWidget : findsNothing, reason: name);
      }
      if (shown.isEmpty) expect(find.text('Aucun dossier foncier'), findsOneWidget);
    }

    testWidgets('l’administratrice choisit Tous, Mes dossiers ou un responsable nommé, sans identifiant affiché', (
      tester,
    ) async {
      await pumpApp(tester, size: desktop);
      await goTo(tester, 'Acquisitions foncières');
      expect(await offered(tester), ['Tous', 'Mes dossiers', responsable], reason: 'aucun dossier : non proposé');
      expect(find.byKey(const Key('acquisition-responsible-note')), findsNothing);
      expect(find.textContaining('00000000-0000'), findsNothing);
      expectOnly([neighbour, rice, prospection]);

      await pick(tester, 'Mes dossiers');
      expectOnly([neighbour, prospection]);
      await pick(tester, responsable);
      expectOnly([rice]);
      await pick(tester, 'Tous');
      expectOnly([neighbour, rice, prospection]);
      expect(find.textContaining('00000000-0000'), findsNothing);
    });

    testWidgets('le responsable se combine avec la ferme et l’échéance, et reste actif quand ils changent', (
      tester,
    ) async {
      await pumpApp(tester, size: desktop);
      await goTo(tester, 'Acquisitions foncières');

      await pick(tester, 'Mes dossiers');
      await tap(tester, chip('Ferme non définie'));
      expectOnly([prospection]);
      await tap(tester, due('withDueDate'));
      expectOnly([prospection]);
      await tap(tester, due('withoutDueDate'));
      expectOnly([]);
      await tap(tester, due('all'));
      expectOnly([prospection]);

      await pick(tester, responsable);
      expectOnly([]);
      await tap(tester, chip('Toutes').first);
      expectOnly([rice]);
      await tap(tester, chip('Ferme non définie'));
      await pick(tester, 'Tous');
      expectOnly([prospection]);
      await tap(tester, chip('Toutes').first);
      expectOnly([neighbour, rice, prospection]);
    });

    testWidgets('le responsable se combine avec l’état', (tester) async {
      await pumpApp(tester, size: desktop);
      await goTo(tester, 'Acquisitions foncières');
      await pick(tester, 'Mes dossiers');
      await tap(tester, find.byKey(const Key('acquisition-status-filter')));
      await tap(tester, entry('Étude').last);
      expectOnly([prospection]);
      await pick(tester, responsable);
      expectOnly([]);
      await pick(tester, 'Tous');
      expectOnly([prospection]);
    });

    testWidgets('un responsable de fermes ne voit que ses dossiers visibles et la limite des noms est signalée', (
      tester,
    ) async {
      await pumpApp(tester, size: desktop, userId: managerHtCe);
      await goTo(tester, 'Acquisitions foncières');
      expect(await offered(tester), ['Tous', 'Mes dossiers'], reason: 'ni son nom dupliqué, ni un nom non accessible');
      expect(find.byKey(const Key('acquisition-responsible-note')), findsOneWidget);
      expect(find.textContaining('leur nom n’est pas accessible'), findsOneWidget);
      expect(find.textContaining('Administratrice'), findsNothing);
      expect(find.textContaining('00000000-0000'), findsNothing);
      expectOnly([neighbour, rice]);

      await pick(tester, 'Mes dossiers');
      expectOnly([rice]);
      await pick(tester, 'Tous');
      expectOnly([neighbour, rice]);
      expect(find.text(prospection), findsNothing, reason: 'dossier central toujours invisible');
    });

    testWidgets('sans droit de lire les équipes, seul « Mes dossiers » est proposé, avec la limite', (tester) async {
      await pumpApp(tester, size: desktop, userId: memberA);
      await goTo(tester, 'Acquisitions foncières');
      expect(await offered(tester), ['Tous', 'Mes dossiers']);
      expect(find.byKey(const Key('acquisition-responsible-note')), findsOneWidget);
      expectOnly([neighbour, prospection]);

      await pick(tester, 'Mes dossiers');
      expectOnly([]);
      await pick(tester, 'Tous');
      expectOnly([neighbour, prospection]);
    });

    testWidgets('un employé sans droit foncier ne reçoit aucun dossier ni nom', (tester) async {
      await pumpApp(tester, size: desktop, userId: employeeHt);
      await goTo(tester, 'Acquisitions foncières');
      expectOnly([]);
      expect(find.byKey(dropdown), findsNothing, reason: 'aucun dossier visible : rien à filtrer');
      expect(find.byKey(const Key('acquisition-responsible-note')), findsNothing);
      expect(find.textContaining('Responsable deux fermes'), findsNothing);
    });

    testWidgets('changer de profil abandonne un choix devenu indisponible au lieu de vider la liste', (tester) async {
      final container = await pumpApp(tester, size: desktop);
      await goTo(tester, 'Acquisitions foncières');
      await pick(tester, responsable);
      expectOnly([rice]);

      container.read(demoUserProvider.notifier).select(managerHtCe);
      await tester.pumpAndSettle();
      expect(await offered(tester), ['Tous', 'Mes dossiers']);
      expectOnly([neighbour, rice]);
    });

    testWidgets('sur téléphone, le filtre tient dans le panneau, sans débordement, et la liste reste atteignable', (
      tester,
    ) async {
      await pumpApp(tester);
      await openFromMore(tester, 'Acquisitions foncières');
      expect(find.byKey(dropdown), findsOneWidget);
      expect(
        tester.getRect(find.byKey(dropdown)).right,
        lessThanOrEqualTo(400),
        reason: 'dans la largeur du téléphone',
      );

      await pick(tester, responsable);
      await tester.scrollUntilVisible(
        find.text(rice),
        200,
        scrollable: find.descendant(of: find.byType(ListView).first, matching: find.byType(Scrollable)).first,
      );
      expect(find.text(rice), findsOneWidget);
      expect(find.text(neighbour), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  testWidgets('un dossier en paiement partiel affiche prix, acomptes vendeur, frais et total payé à l’admin', (
    tester,
  ) async {
    await pumpApp(tester, size: desktop);
    await goTo(tester, 'Acquisitions foncières');
    final file = find.text('Terrain voisin Hautes Terres (démo)');
    await tester.scrollUntilVisible(file, 200, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(file);
    await tester.pumpAndSettle();

    String money(int minor) => formatMoney(minor, currencyCode: 'XTS', decimals: 2);
    expect(find.text('Vendeur partiellement payé'), findsOneWidget);
    expect(find.text('Prix convenu'), findsOneWidget);
    expect(find.text(money(1000000)), findsOneWidget);
    expect(find.text('Payé au vendeur'), findsOneWidget);
    expect(find.text('Reste au vendeur'), findsOneWidget);
    expect(find.text(money(500000)), findsNWidgets(2));
    expect(find.text('Frais payés'), findsOneWidget);
    expect(find.text(money(80000)), findsWidgets);
    expect(find.text('Total payé net'), findsOneWidget);
    expect(find.text(money(580000)), findsOneWidget);
    expect(find.text('Coût total engagé'), findsOneWidget);
    expect(find.text(money(1080000)), findsOneWidget);
    expect(find.text('Promesse de vente (fictive)'), findsOneWidget);
  });

  testWidgets('un dossier payé reste ouvert, avec son blocage et sa synthèse', (tester) async {
    await pumpApp(tester, size: desktop);
    await goTo(tester, 'Acquisitions foncières');
    await tester.tap(find.text('Rizière éloignée Côte Est (démo)'));
    await tester.pumpAndSettle();
    expect(find.text('Dossier foncier'), findsOneWidget);
    expect(find.text('Vendeur intégralement payé'), findsOneWidget);
    expect(find.textContaining('Dossier non clôturé'), findsOneWidget);
    expect(find.text('Démarches administratives'), findsWidgets);
    expect(find.textContaining('Blocage : Limite contestée'), findsOneWidget);
    expect(find.text('Disponible pour l’exploitation'), findsWidgets);
    expect(find.textContaining('Version 2'), findsOneWidget);
    expect(find.text('Estimations en brouillon'), findsOneWidget);
  });

  testWidgets('sans droit documentaire, contacts et pièces sensibles restent masqués', (tester) async {
    await pumpApp(tester, size: desktop, userId: managerHtCe);
    await goTo(tester, 'Acquisitions foncières');
    expect(find.text('Parcelle en prospection, destination à définir (démo)'), findsNothing);
    await tester.tap(find.text('Terrain voisin Hautes Terres (démo)'));
    await tester.pumpAndSettle();
    expect(find.text('Pièce protégée'), findsWidgets);
    expect(find.text('Promesse de vente (fictive)'), findsNothing);
    expect(find.textContaining('+261'), findsNothing);
    expect(find.text('Reste au vendeur'), findsOneWidget);
  });

  testWidgets('un employé n’a accès à aucun dossier foncier', (tester) async {
    await pumpApp(tester, userId: employeeCe);
    await openFromMore(tester, 'Acquisitions foncières');
    expect(find.text('Aucun dossier foncier'), findsOneWidget);
  });

  testWidgets('une panne réseau simulée affiche l’état d’erreur puis la reprise', (tester) async {
    final container = await pumpApp(tester);
    container.read(localSimulationProvider.notifier).setNetworkFailure(true);
    await tester.pumpAndSettle();
    expect(find.text('Connexion impossible'), findsWidgets);
    expect(find.textContaining('panne réseau simulée'), findsOneWidget);

    container.read(localSimulationProvider.notifier).setNetworkFailure(false);
    await tester.pumpAndSettle();
    expect(find.text('Connexion impossible'), findsNothing);
    expect(find.text('Ferme Côte Est (démo)'), findsWidgets);
  });

  testWidgets('le bouton Réessayer relance le chargement', (tester) async {
    final container = await pumpApp(tester);
    container.read(localSimulationProvider.notifier).setNetworkFailure(true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Réessayer').first);
    await tester.pumpAndSettle();
    expect(find.text('Connexion impossible'), findsWidgets);
  });

  testWidgets('les paramètres changent le profil de démonstration', (tester) async {
    final container = await pumpApp(tester);
    await openFromMore(tester, 'Paramètres');
    await tester.scrollUntilVisible(find.text('Employée Côte Est'), 200);
    tester.widget<ListTile>(find.widgetWithText(ListTile, 'Employée Côte Est')).onTap!();
    await tester.pumpAndSettle();
    expect(container.read(demoUserProvider), employeeCe);
    expect(find.textContaining('profil Employée Côte Est'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Simuler une panne réseau'), 200);
    expect(find.text('Simuler une panne réseau'), findsOneWidget);
  });

  testWidgets('sur téléphone, « Plus » ouvre fermes, foncier, assistant et notifications', (tester) async {
    await pumpApp(tester);
    await openFromMore(tester, 'Assistant');
    expect(find.text('Assistant non activé'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField)).enabled, isFalse);

    await openFromMore(tester, 'Notifications');
    expect(find.text('Tâche soumise à validation : Peser les porcs'), findsOneWidget);

    await openFromMore(tester, 'Fermes');
    expect(find.text('3 ferme(s) accessible(s)'), findsOneWidget);
  });

  testWidgets('le bouton de notifications annonce les non-lues', (tester) async {
    await pumpApp(tester);
    await tester.tap(find.byTooltip('Notifications (1 non lues)'));
    await tester.pumpAndSettle();
    expect(find.text('Tâche soumise à validation : Peser les porcs'), findsOneWidget);
  });

  testWidgets('un ordinateur utilise le menu latéral complet', (tester) async {
    await pumpApp(tester, size: desktop);
    expect(find.byType(SideMenu), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
    expect(find.text('Gestion agricole familiale'), findsOneWidget);
    expect(find.text('SITES ET FONCIER'), findsOneWidget);
    expect(tester.getSize(find.byType(SideMenu)).width, SideMenu.expandedWidth);

    await goTo(tester, 'Paramètres');
    expect(find.text('Profil de démonstration'), findsOneWidget);
  });

  testWidgets('une tablette utilise le menu latéral réduit', (tester) async {
    await pumpApp(tester, size: tablet);
    expect(tester.getSize(find.byType(SideMenu)).width, SideMenu.collapsedWidth);
    expect(find.text('Gestion agricole familiale'), findsNothing);
  });

  for (final (name, size) in [('téléphone', phone), ('tablette', tablet), ('ordinateur', desktop)]) {
    testWidgets('aucun débordement de mise en page sur $name', (tester) async {
      await pumpApp(tester, size: size);
      Future<void> visit(String label) async {
        if (size == phone) {
          final primary = find.descendant(of: find.byType(NavigationBar), matching: find.text(label));
          if (primary.evaluate().isNotEmpty) {
            await tester.tap(primary);
            await tester.pumpAndSettle();
          } else {
            await openFromMore(tester, label);
          }
        } else {
          final byTooltip = find.descendant(of: find.byType(SideMenu), matching: find.byTooltip(label));
          await tester.tap(
            byTooltip.evaluate().isNotEmpty
                ? byTooltip.first
                : find.descendant(of: find.byType(SideMenu), matching: find.text(label)),
          );
          await tester.pumpAndSettle();
        }
        expect(tester.takeException(), isNull, reason: '$label sur $name');
      }

      for (final label in ['Tâches', 'Exploitation', 'Finances', 'Fermes', 'Acquisitions foncières', 'Accueil']) {
        await visit(label);
      }
      await visit('Acquisitions foncières');
      final file = find.text('Terrain voisin Hautes Terres (démo)');
      await tester.scrollUntilVisible(file, 200, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(file);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'dossier foncier sur $name');
    });
  }

  testWidgets('le mode connecté renvoie vers une connexion non disponible', (tester) async {
    await pumpApp(
      tester,
      config: AppConfig.resolve(rawMode: 'remote', rawApiBaseUrl: 'https://api.exemple.invalid', isRelease: false),
    );
    expect(find.text('Connexion pas encore disponible'), findsOneWidget);
    expect(find.textContaining('Mode local — données fictives'), findsNothing);
  });

  testWidgets('une configuration invalide est signalée', (tester) async {
    await pumpApp(
      tester,
      config: AppConfig.resolve(rawMode: '', rawApiBaseUrl: '', isRelease: true),
    );
    expect(find.text('Configuration invalide'), findsOneWidget);
  });

  testWidgets('tâches : l’employé conserve un brouillon local avec photo fictive dans son seul périmètre', (
    tester,
  ) async {
    const employeeId = '00000000-0000-4000-8000-000000000103';
    const managerId = '00000000-0000-4000-8000-000000000104';
    const assignedTaskId = '00000000-0000-4000-8000-000000000801';
    const otherTaskId = '00000000-0000-4000-8000-000000000805';

    final container = await pumpApp(tester, size: phone, userId: employeeId);
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('task-report-open-$assignedTaskId')), findsOneWidget);
    expect(find.byKey(const Key('task-report-open-$otherTaskId')), findsNothing);

    final openButton = find.byKey(const Key('task-report-open-$assignedTaskId'));
    await tester.ensureVisible(openButton);
    await tester.pumpAndSettle();
    await tester.tap(openButton);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('task-report-comment-field')), 'Brouillon terrain hors ligne');
    final addPhoto = find.byKey(const Key('task-report-add-photo'));
    await tester.ensureVisible(addPhoto);
    await tester.pumpAndSettle();
    await tester.tap(addPhoto);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('task-report-save')));
    await tester.pumpAndSettle();

    expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsOneWidget);
    expect(find.textContaining('Synchronisé'), findsNothing);

    // Persistance après changement d'écran puis retour sur Tâches.
    await tester.tap(find.text('Accueil'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tâches'));
    await tester.pumpAndSettle();
    expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsOneWidget);

    // Cloisonnement lors du changement de compte.
    container.read(demoUserProvider.notifier).select(managerId);
    await tester.pumpAndSettle();
    expect(find.text('Brouillon local · 1 photo fictive (sur appareil, non envoyée)'), findsNothing);
    expect(find.byKey(const Key('task-report-open-$assignedTaskId')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
