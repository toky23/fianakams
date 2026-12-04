import 'package:fianakams/core/config/app_config.dart';
import 'package:fianakams/core/local/demo_identity.dart';
import 'package:fianakams/features/land_acquisitions/data/land_acquisitions_repository.dart';
import 'package:fianakams/features/land_acquisitions/domain/acquisition_responsibles.dart';
import 'package:fianakams/features/land_acquisitions/domain/land_acquisition.dart';
import 'package:fianakams/features/land_acquisitions/presentation/acquisition_responsibles_providers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../support/fixtures.dart';

final me = demoId('101');
final anna = demoId('104');
final bob = demoId('102');
final stranger = demoId('999');

void main() {
  group('choix de responsables', () {
    test('« Mes dossiers » et les responsables nommés, sans l’identité courante en doublon', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: me,
        responsibleIds: [me, anna, bob, anna, null],
        accessibleNames: {me: 'Moi', anna: 'Anna', bob: 'Bob'},
      );
      expect(options.currentUserId, me);
      expect(options.named.map((c) => c.label), ['Anna', 'Bob']);
      expect(options.hasUnnamed, isFalse);
      expect(options.canFilter, isTrue);
      expect(options.limitation, isNull);
    });

    test('un responsable sans nom accessible n’est ni proposé ni nommé, et la limite est signalée', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: me,
        responsibleIds: [me, stranger],
        accessibleNames: const {},
      );
      expect(options.named, isEmpty);
      expect(options.hasUnnamed, isTrue);
      expect(options.canFilter, isTrue, reason: '« Mes dossiers » reste possible');
      expect(options.limitation, contains('ne sont pas proposés'));
    });

    test('sans dossier visible, il n’y a rien à filtrer ni à signaler', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: me,
        responsibleIds: const [],
        accessibleNames: {anna: 'Anna'},
      );
      expect(options.canFilter, isFalse);
      expect(options.named, isEmpty);
      expect(options.limitation, isNull);
    });

    test('un nom accessible sans dossier visible n’est pas proposé', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: me,
        responsibleIds: [me],
        accessibleNames: {anna: 'Anna'},
      );
      expect(options.named, isEmpty);
      expect(options.hasUnnamed, isFalse);
    });

    test('sans identité fiable, seuls les noms accessibles sont proposés', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: null,
        responsibleIds: [me, anna],
        accessibleNames: {anna: 'Anna'},
      );
      expect(options.named.map((c) => c.label), ['Anna']);
      expect(options.limitation, allOf(contains('« Mes dossiers » n’est pas proposé'), contains('Certains')));
    });

    test('sans identité fiable ni nom accessible, le filtre est indisponible et expliqué', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: null,
        responsibleIds: [anna],
        accessibleNames: const {},
      );
      expect(options.canFilter, isFalse);
      expect(options.limitation, contains('Filtre par responsable indisponible'));
    });

    test('des homonymes restent distinguables sans afficher d’identifiant', () {
      final options = AcquisitionResponsibles.resolve(
        currentUserId: me,
        responsibleIds: [anna, bob],
        accessibleNames: {anna: 'Sam', bob: 'Sam'},
      );
      expect(options.named.map((c) => c.label), ['Sam (1)', 'Sam (2)']);
      expect(options.named.any((c) => c.label.contains('0000')), isFalse);
    });
  });

  group('sélection du responsable', () {
    final options = AcquisitionResponsibles.resolve(
      currentUserId: me,
      responsibleIds: [me, anna],
      accessibleNames: {anna: 'Anna'},
    );

    test('Tous n’envoie aucun filtre, Mes dossiers envoie l’identité courante', () {
      expect(ResponsibleSelection.all.queryUserId(options), isNull);
      expect(ResponsibleSelection.mine.queryUserId(options), me);
    });

    test('un responsable proposé est envoyé ; un choix qui n’est plus proposé revient à Tous', () {
      expect(ResponsibleSelection.member(anna).queryUserId(options), anna);
      expect(ResponsibleSelection.member(stranger).queryUserId(options), isNull);
    });

    test('Mes dossiers sans identité fiable n’envoie rien et revient à Tous', () {
      const unverified = AcquisitionResponsibles();
      expect(ResponsibleSelection.mine.queryUserId(unverified), isNull);
      expect(ResponsibleSelection.mine.effective(unverified), ResponsibleSelection.all);
      expect(ResponsibleSelection.mine.effective(options), ResponsibleSelection.mine);
      expect(ResponsibleSelection.member(stranger).effective(options), ResponsibleSelection.all);
    });
  });

  group('filtre serveur', () {
    test('le responsable rejoint la requête et l’égalité, sans écraser les autres filtres', () {
      final filter = AcquisitionFilter(destination: 'none', status: AcquisitionStatus.study, responsibleUserId: me);
      expect(filter.toQuery(), {'destination': 'none', 'status': 'study', 'responsibleUserId': me});
      expect(const AcquisitionFilter().toQuery(), isEmpty);
      expect(filter, AcquisitionFilter(destination: 'none', status: AcquisitionStatus.study, responsibleUserId: me));
      expect(
        filter.hashCode,
        AcquisitionFilter(destination: 'none', status: AcquisitionStatus.study, responsibleUserId: me).hashCode,
      );
      expect(filter, isNot(const AcquisitionFilter(destination: 'none', status: AcquisitionStatus.study)));
    });
  });

  group('identité courante', () {
    String? currentUser(AppConfig config, {String? selected}) {
      final container = ProviderContainer(overrides: [appConfigProvider.overrideWithValue(config)]);
      addTearDown(container.dispose);
      if (selected != null) container.read(demoUserProvider.notifier).select(selected);
      return container.read(acquisitionCurrentUserIdProvider);
    }

    test('fiable en mode local, et suit le profil choisi', () {
      expect(currentUser(const AppConfig.local()), demoUserId);
      expect(currentUser(const AppConfig.local(), selected: managerHtCe), managerHtCe);
    });

    test('indisponible en mode connecté : aucune session côté application', () {
      final remote = AppConfig.resolve(rawMode: 'remote', rawApiBaseUrl: 'https://api.exemple.org', isRelease: false);
      expect(remote.mode, AppMode.remote);
      expect(currentUser(remote), isNull);
    });
  });
}
