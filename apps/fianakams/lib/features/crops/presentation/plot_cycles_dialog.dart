import 'dart:convert';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/errors/app_failure.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../../tasks/presentation/task_report_drafts_providers.dart';
import '../data/crops_repository.dart';
import '../domain/crop_cycle.dart';
import '../domain/plot.dart';
import 'crops_providers.dart';

final _localDatePattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool _isValidLocalDate(String value) {
  if (!_localDatePattern.hasMatch(value)) return false;
  final parts = value.split('-');
  final year = int.parse(parts[0]);
  final month = int.parse(parts[1]);
  final day = int.parse(parts[2]);
  final parsed = DateTime.utc(year, month, day);
  return parsed.year == year && parsed.month == month && parsed.day == day;
}

Future<void> showPlotCyclesDialog(
  BuildContext context, {
  required String organizationId,
  required String initialUserId,
  required Plot plot,
  required bool isFarmManager,
}) {
  return showDialog<void>(
    context: context,
    builder: (context) => _PlotCyclesDialog(
      organizationId: organizationId,
      initialUserId: initialUserId,
      plot: plot,
      initialIsFarmManager: isFarmManager,
    ),
  );
}

class _PlotCyclesDialog extends ConsumerStatefulWidget {
  const _PlotCyclesDialog({
    required this.organizationId,
    required this.initialUserId,
    required this.plot,
    required this.initialIsFarmManager,
  });

  final String organizationId;
  final String initialUserId;
  final Plot plot;
  final bool initialIsFarmManager;

  @override
  ConsumerState<_PlotCyclesDialog> createState() => _PlotCyclesDialogState();
}

class _PlotCyclesDialogState extends ConsumerState<_PlotCyclesDialog> {
  static final _random = Random.secure();

  static String _newIdempotencyKey(String prefix) {
    final ts = DateTime.now().microsecondsSinceEpoch.toRadixString(36);
    final rand = _random.nextInt(1 << 32).toRadixString(36);
    return '$prefix-$ts-$rand';
  }

  final _speciesCtrl = TextEditingController();
  final _varietyCtrl = TextEditingController();
  final _plannedStartCtrl = TextEditingController();
  final _actualStartCtrl = TextEditingController();
  final _plannedEndCtrl = TextEditingController();
  final _actualEndCtrl = TextEditingController();

  String? _openIdempotencyKey;
  String? _openPayloadFingerprint;
  bool _openAttemptAmbiguous = false;

  String? _closeIdempotencyKey;
  String? _closePayloadFingerprint;
  bool _closeAttemptAmbiguous = false;

  String? _errorMessage;
  bool _submitting = false;
  bool _closingDialog = false;

  PlotCyclesKey get _key => (organizationId: widget.organizationId, farmId: widget.plot.farmId, plotId: widget.plot.id);

  @override
  void dispose() {
    _speciesCtrl.dispose();
    _varietyCtrl.dispose();
    _plannedStartCtrl.dispose();
    _actualStartCtrl.dispose();
    _plannedEndCtrl.dispose();
    _actualEndCtrl.dispose();
    super.dispose();
  }

  bool _isSameIdentityAndScope() {
    final currentUserId = ref.read(taskCurrentUserIdProvider);
    if (currentUserId != widget.initialUserId) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    if (orgAsync.isLoading || orgAsync.hasError || orgAsync.value?.organization.id != widget.organizationId) {
      return false;
    }
    final scopeAsync = ref.read(farmScopeProvider);
    if (scopeAsync.isLoading || scopeAsync.hasError) return false;
    final scope = scopeAsync.value;
    return scope != null && scope.farms.any((f) => f.farm.id == widget.plot.farmId);
  }

  void _closeIfIdentityOrScopeChanged() {
    if (_closingDialog || !mounted) return;
    final currentUserId = ref.read(taskCurrentUserIdProvider);
    final orgAsync = ref.read(currentOrganizationProvider);
    final scopeAsync = ref.read(farmScopeProvider);
    final identityChanged = currentUserId != widget.initialUserId;
    final orgChanged = !orgAsync.isLoading && orgAsync.value?.organization.id != widget.organizationId;
    final farmLost =
        !scopeAsync.isLoading &&
        (scopeAsync.hasError ||
            scopeAsync.value == null ||
            !scopeAsync.value!.farms.any((f) => f.farm.id == widget.plot.farmId));
    if (identityChanged || orgChanged || farmLost) {
      _closingDialog = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && Navigator.of(context).canPop()) {
          Navigator.of(context).pop();
        }
      });
    }
  }

  bool _isCurrentFarmManager() {
    if (!_isSameIdentityAndScope()) return false;
    final scope = ref.read(farmScopeProvider).value;
    if (scope == null) return false;
    return scope.farms.any((f) => f.farm.id == widget.plot.farmId && f.isManager);
  }

  Future<void> _submitOpen() async {
    if (_submitting || !_isCurrentFarmManager()) return;
    final species = _speciesCtrl.text.trim();
    final variety = _varietyCtrl.text.trim();
    final plannedStart = _plannedStartCtrl.text.trim();
    final actualStartRaw = _actualStartCtrl.text.trim();
    final plannedEndRaw = _plannedEndCtrl.text.trim();
    final actualStart = actualStartRaw.isEmpty ? null : actualStartRaw;
    final plannedEnd = plannedEndRaw.isEmpty ? null : plannedEndRaw;

    if (species.isEmpty) {
      setState(() => _errorMessage = 'L’espèce cultivée est requise.');
      return;
    }
    if (!_isValidLocalDate(plannedStart)) {
      setState(() => _errorMessage = 'Date de début prévue invalide (format AAAA-MM-JJ).');
      return;
    }
    if (actualStart != null && !_isValidLocalDate(actualStart)) {
      setState(() => _errorMessage = 'Date de début réelle invalide (format AAAA-MM-JJ).');
      return;
    }
    if (plannedEnd != null && !_isValidLocalDate(plannedEnd)) {
      setState(() => _errorMessage = 'Date de fin prévue invalide (format AAAA-MM-JJ).');
      return;
    }
    if (plannedEnd != null && plannedEnd.compareTo(plannedStart) < 0) {
      setState(() => _errorMessage = 'La date de fin prévue ne peut pas précéder le début prévu.');
      return;
    }
    if (actualStart != null && plannedEnd != null && plannedEnd.compareTo(actualStart) < 0) {
      setState(() => _errorMessage = 'La date de fin prévue ne peut pas précéder le début réel.');
      return;
    }

    final fingerprint = jsonEncode({
      'species': species,
      'variety': variety,
      'plannedStartDate': plannedStart,
      'actualStartDate': actualStart,
      'plannedEndDate': plannedEnd,
    });

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      // Si une tentative précédente était ambiguë et que l'utilisateur a volontairement modifié
      // le payload, on rafraîchit/réconcilie d'abord l'état serveur avant de générer une nouvelle clé.
      if (_openAttemptAmbiguous && _openPayloadFingerprint != null && _openPayloadFingerprint != fingerprint) {
        final refreshed = await ref.refresh(plotCyclesProvider(_key).future);
        ref.invalidate(plotsProvider);
        if (!mounted || !_isSameIdentityAndScope()) return;
        if (refreshed.any((c) => c.status == CropCycleStatus.active)) {
          _openIdempotencyKey = null;
          _openPayloadFingerprint = null;
          _openAttemptAmbiguous = false;
          setState(
            () => _errorMessage =
                'Un cycle actif existe déjà sur cette parcelle après synchronisation. Vérifiez l’historique ci-dessous.',
          );
          return;
        }
        _openIdempotencyKey = _newIdempotencyKey('cycle-open');
        _openPayloadFingerprint = fingerprint;
        _openAttemptAmbiguous = false;
      } else if (_openIdempotencyKey == null || _openPayloadFingerprint != fingerprint) {
        _openIdempotencyKey = _newIdempotencyKey('cycle-open');
        _openPayloadFingerprint = fingerprint;
      }

      final idemKey = _openIdempotencyKey!;
      await ref
          .read(cropsRepositoryProvider)
          .openPlotCycle(
            organizationId: widget.organizationId,
            farmId: widget.plot.farmId,
            plotId: widget.plot.id,
            idempotencyKey: idemKey,
            species: species,
            variety: variety,
            plannedStartDate: plannedStart,
            actualStartDate: actualStart,
            plannedEndDate: plannedEnd,
          );
      if (!mounted || !_isSameIdentityAndScope()) return;
      _openIdempotencyKey = null;
      _openPayloadFingerprint = null;
      _openAttemptAmbiguous = false;
      _speciesCtrl.clear();
      _varietyCtrl.clear();
      _plannedStartCtrl.clear();
      _actualStartCtrl.clear();
      _plannedEndCtrl.clear();
      ref.invalidate(plotCyclesProvider(_key));
      ref.invalidate(plotsProvider);
    } on AppFailure catch (e) {
      if (!mounted || !_isSameIdentityAndScope()) return;
      if (e is ValidationFailure || e is PermissionFailure || e is NotFoundFailure || e is ConflictFailure) {
        _openIdempotencyKey = null;
        _openPayloadFingerprint = null;
        _openAttemptAmbiguous = false;
      } else {
        _openAttemptAmbiguous = true;
      }
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted || !_isSameIdentityAndScope()) return;
      _openAttemptAmbiguous = true;
      setState(() => _errorMessage = 'Impossible d’ouvrir le cycle cultural. Vous pouvez réessayer.');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  Future<void> _submitClose(CropCycle activeCycle) async {
    if (_submitting || !_isCurrentFarmManager()) return;
    final actualEnd = _actualEndCtrl.text.trim();
    if (!_isValidLocalDate(actualEnd)) {
      setState(() => _errorMessage = 'Date de clôture invalide (format AAAA-MM-JJ).');
      return;
    }
    if (actualEnd.compareTo(activeCycle.startReferenceDate) < 0) {
      setState(
        () => _errorMessage =
            'La date de clôture doit être postérieure ou égale au ${formatLocalDate(activeCycle.startReferenceDate)}.',
      );
      return;
    }

    final fingerprint = jsonEncode({'cycleId': activeCycle.id, 'actualEndDate': actualEnd});

    setState(() {
      _submitting = true;
      _errorMessage = null;
    });

    try {
      if (_closeAttemptAmbiguous && _closePayloadFingerprint != null && _closePayloadFingerprint != fingerprint) {
        final refreshed = await ref.refresh(plotCyclesProvider(_key).future);
        ref.invalidate(plotsProvider);
        if (!mounted || !_isSameIdentityAndScope()) return;
        final stillActive = refreshed.any((c) => c.id == activeCycle.id && c.status == CropCycleStatus.active);
        if (!stillActive) {
          _closeIdempotencyKey = null;
          _closePayloadFingerprint = null;
          _closeAttemptAmbiguous = false;
          setState(
            () => _errorMessage = 'Ce cycle est déjà clôturé après synchronisation. L’historique a été mis à jour.',
          );
          return;
        }
        _closeIdempotencyKey = _newIdempotencyKey('cycle-close');
        _closePayloadFingerprint = fingerprint;
        _closeAttemptAmbiguous = false;
      } else if (_closeIdempotencyKey == null || _closePayloadFingerprint != fingerprint) {
        _closeIdempotencyKey = _newIdempotencyKey('cycle-close');
        _closePayloadFingerprint = fingerprint;
      }

      final idemKey = _closeIdempotencyKey!;
      await ref
          .read(cropsRepositoryProvider)
          .closePlotCycle(
            organizationId: widget.organizationId,
            farmId: widget.plot.farmId,
            plotId: widget.plot.id,
            cycleId: activeCycle.id,
            idempotencyKey: idemKey,
            actualEndDate: actualEnd,
          );
      if (!mounted || !_isSameIdentityAndScope()) return;
      _closeIdempotencyKey = null;
      _closePayloadFingerprint = null;
      _closeAttemptAmbiguous = false;
      _actualEndCtrl.clear();
      ref.invalidate(plotCyclesProvider(_key));
      ref.invalidate(plotsProvider);
    } on AppFailure catch (e) {
      if (!mounted || !_isSameIdentityAndScope()) return;
      if (e is ValidationFailure || e is PermissionFailure || e is NotFoundFailure || e is ConflictFailure) {
        _closeIdempotencyKey = null;
        _closePayloadFingerprint = null;
        _closeAttemptAmbiguous = false;
      } else {
        _closeAttemptAmbiguous = true;
      }
      setState(() => _errorMessage = e.message);
    } catch (_) {
      if (!mounted || !_isSameIdentityAndScope()) return;
      _closeAttemptAmbiguous = true;
      setState(() => _errorMessage = 'Impossible de clôturer le cycle cultural. Vous pouvez réessayer.');
    } finally {
      if (mounted) {
        setState(() => _submitting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(taskCurrentUserIdProvider, (_, _) => _closeIfIdentityOrScopeChanged());
    ref.listen(farmScopeProvider, (_, _) => _closeIfIdentityOrScopeChanged());
    ref.listen(currentOrganizationProvider, (_, _) => _closeIfIdentityOrScopeChanged());

    final canManageApi = ref.watch(canManageCropCyclesProvider);
    final currentUserId = ref.watch(taskCurrentUserIdProvider);
    final orgAsync = ref.watch(currentOrganizationProvider);
    final scopeAsync = ref.watch(farmScopeProvider);
    final scopeReady =
        currentUserId == widget.initialUserId &&
        !orgAsync.isLoading &&
        !orgAsync.hasError &&
        orgAsync.value?.organization.id == widget.organizationId &&
        !scopeAsync.isLoading &&
        !scopeAsync.hasError &&
        scopeAsync.value != null;
    final isFarmManager =
        scopeReady && scopeAsync.value!.farms.any((f) => f.farm.id == widget.plot.farmId && f.isManager);
    final canEdit = canManageApi && isFarmManager && !widget.plot.isArchived;

    return AlertDialog(
      title: Text('Cycles culturaux · ${widget.plot.name}'),
      content: SizedBox(
        width: 560,
        child: AsyncValueView(
          value: ref.watch(plotCyclesProvider(_key)),
          onRetry: () => ref.invalidate(plotCyclesProvider(_key)),
          data: (cycles) {
            final activeCycle = cycles.where((c) => c.status == CropCycleStatus.active).firstOrNull;
            return SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_errorMessage != null) ...[
                    Text(
                      _errorMessage!,
                      key: const Key('plot-cycles-error'),
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                    const SizedBox(height: FkSpacing.sm),
                  ],
                  if (canEdit && activeCycle == null) ...[
                    FkCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Ouvrir un cycle actif', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-species-input'),
                            controller: _speciesCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Espèce *',
                              hintText: 'Ex. Maïs, Riz, Haricot',
                            ),
                          ),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-variety-input'),
                            controller: _varietyCtrl,
                            decoration: const InputDecoration(labelText: 'Variété (facultatif)'),
                          ),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-planned-start-input'),
                            controller: _plannedStartCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Début prévu (AAAA-MM-JJ) *',
                              hintText: '2026-11-15',
                            ),
                          ),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-actual-start-input'),
                            controller: _actualStartCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Début réel (AAAA-MM-JJ, facultatif)',
                              hintText: '2026-11-16',
                            ),
                          ),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-planned-end-input'),
                            controller: _plannedEndCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Fin prévue (AAAA-MM-JJ, facultatif)',
                              hintText: '2027-03-01',
                            ),
                          ),
                          const SizedBox(height: FkSpacing.md),
                          FilledButton(
                            key: const Key('cycle-open-submit'),
                            onPressed: _submitting ? null : _submitOpen,
                            child: Text(_submitting ? 'Ouverture…' : 'Ouvrir le cycle'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: FkSpacing.md),
                  ],
                  if (canEdit && activeCycle != null) ...[
                    FkCard(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text('Clôturer le cycle actif', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: FkSpacing.xs),
                          Text(
                            '${activeCycle.species}${activeCycle.variety.isEmpty ? '' : ' · ${activeCycle.variety}'}',
                          ),
                          const SizedBox(height: FkSpacing.sm),
                          TextField(
                            key: const Key('cycle-actual-end-input'),
                            controller: _actualEndCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Date de clôture réelle (AAAA-MM-JJ) *',
                              hintText: '2027-01-25',
                            ),
                          ),
                          const SizedBox(height: FkSpacing.md),
                          FilledButton(
                            key: const Key('cycle-close-submit'),
                            onPressed: _submitting ? null : () => _submitClose(activeCycle),
                            child: Text(_submitting ? 'Clôture…' : 'Clôturer le cycle'),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: FkSpacing.md),
                  ],
                  Text('Historique des cycles (${cycles.length})', style: Theme.of(context).textTheme.titleSmall),
                  const SizedBox(height: FkSpacing.sm),
                  if (cycles.isEmpty)
                    const Text('Aucun cycle enregistré sur cette parcelle.')
                  else
                    for (final cycle in cycles)
                      Padding(
                        padding: const EdgeInsets.only(bottom: FkSpacing.sm),
                        child: FkCard(
                          padding: EdgeInsets.zero,
                          child: ListTile(
                            key: Key('crop-cycle-item-${cycle.id}'),
                            title: Text(cycle.variety.isEmpty ? cycle.species : '${cycle.species} · ${cycle.variety}'),
                            subtitle: Text(
                              [
                                'Début prévu : ${formatLocalDate(cycle.plannedStartDate)}',
                                if (cycle.actualStartDate != null)
                                  'Début réel : ${formatLocalDate(cycle.actualStartDate!)}',
                                if (cycle.plannedEndDate != null)
                                  'Fin prévue : ${formatLocalDate(cycle.plannedEndDate!)}',
                                if (cycle.actualEndDate != null)
                                  'Clôturé le : ${formatLocalDate(cycle.actualEndDate!)}',
                              ].join(' · '),
                            ),
                            trailing: FkStatusBadge(
                              label: cycle.status.label,
                              tone: switch (cycle.status) {
                                CropCycleStatus.active => FkTone.success,
                                CropCycleStatus.planned => FkTone.info,
                                CropCycleStatus.closed => FkTone.neutral,
                              },
                            ),
                          ),
                        ),
                      ),
                ],
              ),
            );
          },
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Fermer'))],
    );
  }
}
