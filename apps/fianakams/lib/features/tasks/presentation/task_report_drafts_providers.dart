import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../core/api/api_client.dart';
import '../../../core/config/app_config.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/storage/local_database.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../data/fictitious_photo.dart';
import '../data/task_report_drafts_repository.dart';
import '../data/task_report_sync_service.dart';
import '../domain/task_report_draft.dart';
import 'tasks_providers.dart';

AppConfig? _readOptionalConfig(Ref ref) {
  try {
    return ref.watch(appConfigProvider);
  } on UnimplementedError {
    return null;
  } on ProviderException catch (error) {
    if (error.exception is UnimplementedError) return null;
    rethrow;
  }
}

/// Identité courante pour la saisie de brouillon local de compte rendu.
///
/// En mode `local` et `localApi`, suit le profil de démonstration actif.
/// En mode `remote`, retourne `null` tant que l'identifiant du compte n'est pas fourni par le contrat :
/// aucune identité n'est devinée et aucun droit n'est élargi.
final taskCurrentUserIdProvider = Provider<String?>((ref) {
  final config = _readOptionalConfig(ref);
  if (config == null) return null;
  return switch (config.mode) {
    AppMode.local || AppMode.localApi => ref.watch(demoUserProvider),
    AppMode.remote => null,
  };
});

/// L'envoi et la reprise de comptes rendus photo via API ne sont actifs qu'en mode `localApi`
/// pointant vers une origine loopback explicite (`http://127.0.0.1:<port>` ou `http://localhost:<port>`).
/// Tout hôte non loopback, le mode `local` et le mode `remote` (production) restent strictement désactivés.
final canSyncTaskReportsProvider = Provider<bool>((ref) {
  final config = _readOptionalConfig(ref);
  if (config == null || config.mode != AppMode.localApi) return false;
  return ApiClient.isAllowedLocalApiBaseUrl(config.apiBaseUrl);
});

/// Paramètres bornés de la sonde `/v1/health` utilisée en mode `localApi` pour détecter
/// automatiquement le retour de disponibilité du serveur local.
@immutable
class TaskReportSyncProbeConfig {
  const TaskReportSyncProbeConfig({
    this.initialDelay = const Duration(seconds: 2),
    this.maxDelay = const Duration(seconds: 30),
    this.maxAttempts = 12,
  });

  final Duration initialDelay;
  final Duration maxDelay;
  final int maxAttempts;

  Duration delayForAttempt(int attempt) {
    if (attempt <= 0) return initialDelay;
    var millis = initialDelay.inMilliseconds;
    final maxMillis = maxDelay.inMilliseconds;
    for (var i = 0; i < attempt && millis < maxMillis; i += 1) {
      millis = millis * 2;
      if (millis > maxMillis) millis = maxMillis;
    }
    return Duration(milliseconds: millis);
  }
}

final taskReportSyncProbeConfigProvider = Provider<TaskReportSyncProbeConfig>(
  (ref) => const TaskReportSyncProbeConfig(),
);

final taskPhotoPickerProvider = Provider<TaskPhotoPicker>((ref) => const FictitiousTaskPhotoPicker());

final taskReportDraftsRepositoryProvider = Provider<TaskReportDraftsRepository>(
  (ref) => TaskReportDraftsRepository(ref.watch(localDatabaseProvider)),
);

final taskReportSyncServiceProvider = Provider<TaskReportSyncService?>((ref) {
  if (!ref.watch(canSyncTaskReportsProvider)) return null;
  return TaskReportSyncService(
    api: ref.watch(apiClientProvider),
    drafts: ref.watch(taskReportDraftsRepositoryProvider),
    clock: ref.watch(clockProvider),
  );
});

@immutable
class TaskReportSyncUiState {
  const TaskReportSyncUiState({
    this.syncing = false,
    this.backendReachable = true,
    this.probeActive = false,
    this.probeAttempts = 0,
    this.lastResult,
  });

  final bool syncing;
  final bool backendReachable;
  final bool probeActive;
  final int probeAttempts;
  final TaskReportSyncBatchResult? lastResult;
}

class _ActiveSyncScope {
  const _ActiveSyncScope({
    required this.organizationId,
    required this.userId,
    required this.farmIds,
    required this.syncService,
    required this.api,
  });

  final String organizationId;
  final String userId;
  final Set<String> farmIds;
  final TaskReportSyncService syncService;
  final ApiClient api;
}

/// Pilote l'envoi et la reprise automatique des comptes rendus photo en mode `localApi` loopback.
///
/// Lorsqu'au moins un brouillon est en attente d'envoi (`queued` / `syncing`), y compris lors d'un
/// démarrage à froid avec serveur local éteint (avant résolution de `org`/`farmScope`), une sonde
/// légère et bornée (`GET /v1/health` avec backoff exponentiel et budget strict `maxAttempts`)
/// détecte le retour du backend local, revalide le périmètre auprès du serveur, puis relance l'envoi
/// strictement dans ce périmètre sans aucune intervention manuelle.
/// Strictement inactif hors loopback, en mode `local` et en mode `remote` (production).
class TaskReportSyncController extends Notifier<TaskReportSyncUiState> {
  bool _inFlight = false;
  bool _probing = false;
  bool _disposed = false;
  Timer? _probeTimer;
  int _probeAttempts = 0;

  @override
  TaskReportSyncUiState build() {
    _disposed = false;
    _cancelProbeTimer();
    _probeAttempts = 0;

    final canSync = ref.watch(canSyncTaskReportsProvider);
    ref.onDispose(() {
      _disposed = true;
      _cancelProbeTimer();
    });

    if (!canSync) {
      return const TaskReportSyncUiState();
    }

    // Réinitialise la sonde si le compte actif change.
    ref.listen<String?>(taskCurrentUserIdProvider, (_, _) {
      if (_disposed) return;
      _cancelProbeTimer();
      _probeAttempts = 0;
    });

    // Réagir aux chargements, erreurs réseau au démarrage à froid et changements de file d'attente.
    ref.listen<AsyncValue<Map<String, TaskReportDraft>>>(
      taskReportDraftsProvider,
      (_, next) => _onDraftsUpdated(next),
      fireImmediately: true,
    );

    return const TaskReportSyncUiState();
  }

  void _onDraftsUpdated(AsyncValue<Map<String, TaskReportDraft>> draftsAsync) {
    if (_disposed || draftsAsync.isLoading) return;

    final maxAttempts = ref.read(taskReportSyncProbeConfigProvider).maxAttempts;
    if (_probeAttempts >= maxAttempts) {
      // Budget de réessais automatiques épuisé : attendre onAppResumed() ou syncPendingNow().
      return;
    }

    if (draftsAsync.hasError) {
      // Démarrage à froid ou perte de périmètre (org/farmScope en erreur réseau) :
      // lancer une vérification SQLite locale pour savoir s'il faut démarrer la sonde `/v1/health`.
      if (!_inFlight && !_probing && _probeTimer == null) {
        scheduleMicrotask(() {
          if (!_disposed) {
            unawaited(_probeAndSync());
          }
        });
      }
      return;
    }

    final drafts = draftsAsync.value;
    if (drafts == null) return;
    final hasPending = drafts.values.any((d) => d.needsSync);
    if (!hasPending) {
      _cancelProbeTimer();
      _probeAttempts = 0;
      if (state.probeActive || state.probeAttempts != 0) {
        state = TaskReportSyncUiState(
          syncing: state.syncing,
          backendReachable: state.backendReachable,
          probeActive: false,
          probeAttempts: 0,
          lastResult: state.lastResult,
        );
      }
      return;
    }
    if (!_inFlight && !_probing && _probeTimer == null) {
      scheduleMicrotask(() {
        if (!_disposed) {
          unawaited(_probeAndSync());
        }
      });
    }
  }

  /// Appelé au retour au premier plan de l'application (réouverture) pour relancer une
  /// vérification immédiate avec un nouveau budget de réessais en mode `localApi` loopback.
  Future<void> onAppResumed() async {
    if (_disposed || !ref.read(canSyncTaskReportsProvider)) return;
    _cancelProbeTimer();
    _probeAttempts = 0;
    await _probeAndSync();
  }

  /// Déclenche une tentative immédiate d'envoi pour le périmètre actif (par exemple après
  /// mise en file ou action explicite). Si le backend local est temporairement injoignable,
  /// démarre automatiquement la sonde bornée `/v1/health`.
  Future<TaskReportSyncBatchResult?> syncPendingNow() async {
    if (_disposed || _inFlight) return null;
    if (!ref.read(canSyncTaskReportsProvider)) return null;
    _cancelProbeTimer();
    _probeAttempts = 0;
    return _probeAndSync(forceEvenIfIdle: true);
  }

  _ActiveSyncScope? _captureActiveScope() {
    if (_disposed || !ref.read(canSyncTaskReportsProvider)) return null;
    final syncService = ref.read(taskReportSyncServiceProvider);
    final userId = ref.read(taskCurrentUserIdProvider);
    final orgAsync = ref.read(currentOrganizationProvider);
    final scopeAsync = ref.read(farmScopeProvider);
    final organizationId = orgAsync.isLoading || orgAsync.hasError ? null : orgAsync.value?.organization.id;
    final scope = scopeAsync.isLoading || scopeAsync.hasError ? null : scopeAsync.value;
    if (syncService == null || userId == null || organizationId == null || scope == null) {
      return null;
    }
    final farmIds = scope.farms.map((f) => f.farm.id).toSet();
    if (farmIds.isEmpty) return null;
    return _ActiveSyncScope(
      organizationId: organizationId,
      userId: userId,
      farmIds: farmIds,
      syncService: syncService,
      api: ref.read(apiClientProvider),
    );
  }

  bool _isScopeStillActive(_ActiveSyncScope captured) {
    if (_disposed) return false;
    if (!ref.read(canSyncTaskReportsProvider)) return false;
    if (ref.read(taskCurrentUserIdProvider) != captured.userId) return false;
    final currentOrg = ref.read(currentOrganizationProvider);
    if (currentOrg.isLoading || currentOrg.hasError || currentOrg.value?.organization.id != captured.organizationId) {
      return false;
    }
    final currentScope = ref.read(farmScopeProvider);
    final currentFarms = currentScope.value?.farms;
    if (currentScope.isLoading || currentScope.hasError || currentFarms == null) return false;
    final currentFarmIds = currentFarms.map((f) => f.farm.id).toSet();
    return captured.farmIds.every(currentFarmIds.contains);
  }

  Future<bool> _hasPendingDraftsInScope(_ActiveSyncScope scope) async {
    final pending = await ref
        .read(taskReportDraftsRepositoryProvider)
        .listSyncableForScope(organizationId: scope.organizationId, userId: scope.userId, farmIds: scope.farmIds);
    return pending.isNotEmpty;
  }

  Future<bool> _checkBackendHealth(ApiClient api) async {
    try {
      final response = await api.getJson('/v1/health');
      return response['status'] == 'ok';
    } on AppFailure {
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Revalide automatiquement `org` et `farmScope` auprès du serveur local après un démarrage
  /// à froid hors ligne, sans jamais autoriser un envoi tant que le périmètre n'est pas confirmé.
  Future<_ActiveSyncScope?> _revalidateScopeFromServer(String expectedUserId) async {
    if (_disposed || !ref.read(canSyncTaskReportsProvider)) return null;
    if (ref.read(taskCurrentUserIdProvider) != expectedUserId) return null;
    ref.invalidate(myOrganizationsProvider);
    try {
      await ref.read(currentOrganizationProvider.future);
      if (_disposed || ref.read(taskCurrentUserIdProvider) != expectedUserId) return null;
      await ref.read(farmScopeProvider.future);
    } catch (_) {
      return null;
    }
    if (_disposed || ref.read(taskCurrentUserIdProvider) != expectedUserId) return null;
    return _captureActiveScope();
  }

  Future<TaskReportSyncBatchResult?> _probeAndSync({bool forceEvenIfIdle = false}) async {
    if (_disposed || _inFlight || _probing) return null;
    if (!ref.read(canSyncTaskReportsProvider)) return null;
    final userId = ref.read(taskCurrentUserIdProvider);
    if (userId == null) return null;

    var scope = _captureActiveScope();
    final ApiClient api = scope?.api ?? ref.read(apiClientProvider);

    _probing = true;
    try {
      if (!forceEvenIfIdle) {
        final hasPending = scope != null
            ? await _hasPendingDraftsInScope(scope)
            : await ref.read(taskReportDraftsRepositoryProvider).hasAnySyncableForUser(userId);
        if (_disposed || !ref.read(canSyncTaskReportsProvider) || ref.read(taskCurrentUserIdProvider) != userId) {
          return null;
        }
        if (scope != null && !_isScopeStillActive(scope)) return null;
        if (!hasPending) {
          _cancelProbeTimer();
          _probeAttempts = 0;
          state = TaskReportSyncUiState(
            syncing: false,
            backendReachable: state.backendReachable,
            probeActive: false,
            probeAttempts: 0,
            lastResult: state.lastResult,
          );
          return null;
        }
      }

      final healthy = await _checkBackendHealth(api);
      if (_disposed || !ref.read(canSyncTaskReportsProvider) || ref.read(taskCurrentUserIdProvider) != userId) {
        return null;
      }

      if (!healthy) {
        _scheduleNextProbe();
        return null;
      }

      // Si le périmètre serveur (org/farmScope) n'était pas encore chargé (démarrage à froid
      // avec API éteinte), on le revalide maintenant auprès du serveur avant tout envoi.
      if (scope == null || !_isScopeStillActive(scope)) {
        scope = await _revalidateScopeFromServer(userId);
        if (scope == null) {
          _scheduleNextProbe();
          return null;
        }
        ref.invalidate(taskReportDraftsProvider);
      }

      // Ne jamais réinitialiser `_probeAttempts` ici : si le transfert/stockage échoue malgré
      // un `/v1/health` OK, le budget de réessais et le backoff doivent continuer à progresser.
      if (!forceEvenIfIdle) {
        final hasPendingInValidatedScope = await _hasPendingDraftsInScope(scope);
        if (!_isScopeStillActive(scope)) return null;
        if (!hasPendingInValidatedScope) {
          _cancelProbeTimer();
          _probeAttempts = 0;
          state = TaskReportSyncUiState(
            syncing: false,
            backendReachable: true,
            probeActive: false,
            probeAttempts: 0,
            lastResult: state.lastResult,
          );
          return null;
        }
      }
    } finally {
      _probing = false;
    }

    return _runSyncForScope(scope);
  }

  Future<TaskReportSyncBatchResult?> _runSyncForScope(_ActiveSyncScope scope) async {
    if (_disposed || _inFlight) return null;
    if (!_isScopeStillActive(scope)) return null;

    _inFlight = true;
    state = TaskReportSyncUiState(
      syncing: true,
      backendReachable: true,
      probeActive: false,
      probeAttempts: _probeAttempts,
      lastResult: state.lastResult,
    );
    try {
      final result = await scope.syncService.syncScope(
        organizationId: scope.organizationId,
        userId: scope.userId,
        farmIds: scope.farmIds,
        isScopeStillActive: () => _isScopeStillActive(scope),
      );

      if (!_isScopeStillActive(scope)) {
        if (!_disposed) {
          state = TaskReportSyncUiState(
            syncing: false,
            backendReachable: state.backendReachable,
            probeActive: false,
            probeAttempts: _probeAttempts,
            lastResult: result,
          );
        }
        return result;
      }

      if (result.retryLaterCount > 0 && !result.abortedByScopeChange) {
        // Si au moins un brouillon a progressé (syncedCount > 0), on réinitialise le budget ;
        // sinon (stockage/transfert toujours en échec malgré health OK), on conserve `_probeAttempts`
        // pour borner strictement les réessais et faire croître le backoff.
        if (result.syncedCount > 0) {
          _probeAttempts = 0;
        }
        _scheduleNextProbe();
      } else {
        _cancelProbeTimer();
        _probeAttempts = 0;
        state = TaskReportSyncUiState(
          syncing: false,
          backendReachable: true,
          probeActive: false,
          probeAttempts: 0,
          lastResult: result,
        );
      }

      ref.invalidate(taskReportDraftsProvider);
      if (result.syncedCount > 0) {
        ref.invalidate(tasksProvider);
      }
      return result;
    } finally {
      _inFlight = false;
      if (!_disposed && state.syncing) {
        state = TaskReportSyncUiState(
          syncing: false,
          backendReachable: state.backendReachable,
          probeActive: _probeTimer != null,
          probeAttempts: _probeAttempts,
          lastResult: state.lastResult,
        );
      }
    }
  }

  void _scheduleNextProbe() {
    if (_disposed || !ref.read(canSyncTaskReportsProvider)) return;
    final config = ref.read(taskReportSyncProbeConfigProvider);
    if (_probeAttempts >= config.maxAttempts) {
      _cancelProbeTimer();
      state = TaskReportSyncUiState(
        syncing: false,
        backendReachable: false,
        probeActive: false,
        probeAttempts: _probeAttempts,
        lastResult: state.lastResult,
      );
      return;
    }

    final delay = config.delayForAttempt(_probeAttempts);
    _probeAttempts += 1;
    _cancelProbeTimer();
    state = TaskReportSyncUiState(
      syncing: false,
      backendReachable: false,
      probeActive: true,
      probeAttempts: _probeAttempts,
      lastResult: state.lastResult,
    );
    _probeTimer = Timer(delay, () {
      _probeTimer = null;
      if (!_disposed) {
        unawaited(_probeAndSync());
      }
    });
  }

  void _cancelProbeTimer() {
    _probeTimer?.cancel();
    _probeTimer = null;
  }
}

final taskReportSyncControllerProvider = NotifierProvider<TaskReportSyncController, TaskReportSyncUiState>(
  TaskReportSyncController.new,
);

/// Brouillons locaux du compte actif pour l'entreprise et les fermes du périmètre courant,
/// indexés par identifiant de tâche.
///
/// Vide si aucun utilisateur fiable n'est identifié (mode connecté actuel ou vue sans configuration).
final taskReportDraftsProvider = FutureProvider<Map<String, TaskReportDraft>>((ref) async {
  final userId = ref.watch(taskCurrentUserIdProvider);
  if (userId == null) return const {};
  final organizationId = await currentOrganizationId(ref);
  final scope = await ref.watch(farmScopeProvider.future);
  final farmIds = scope.farms.map((f) => f.farm.id).toSet();
  return ref
      .watch(taskReportDraftsRepositoryProvider)
      .listForScope(organizationId: organizationId, userId: userId, farmIds: farmIds);
});
