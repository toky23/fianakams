import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme.dart';
import '../../../core/local/demo_identity.dart';
import '../../../core/ui/formatters.dart';
import '../../farms/domain/farm.dart';
import '../../farms/presentation/farm_providers.dart';
import '../../organization/presentation/organization_providers.dart';
import '../domain/task_recurrence_preview.dart';
import 'tasks_providers.dart';

/// Ouvre l'aperçu local en lecture seule d'une série mensuelle (jour 1 à 31, 31 par défaut) pour la ferme choisie.
/// Aucune création de tâche, aucune écriture réseau : données exclusivement fictives.
///
/// Le dialogue se ferme automatiquement dès que le profil, l'entreprise, la ferme ou le mode change.
Future<void> showTaskRecurrencePreviewDialog(
  BuildContext context, {
  required String organizationId,
  required MyFarm farm,
  required String userId,
}) {
  if (!farm.isManager) return Future.value();
  return showDialog<void>(
    context: context,
    builder: (context) => _TaskRecurrencePreviewDialog(organizationId: organizationId, farm: farm, userId: userId),
  );
}

class _TaskRecurrencePreviewDialog extends ConsumerStatefulWidget {
  const _TaskRecurrencePreviewDialog({required this.organizationId, required this.farm, required this.userId});

  final String organizationId;
  final MyFarm farm;
  final String userId;

  @override
  ConsumerState<_TaskRecurrencePreviewDialog> createState() => _TaskRecurrencePreviewDialogState();
}

class _TaskRecurrencePreviewDialogState extends ConsumerState<_TaskRecurrencePreviewDialog> {
  static const _commonYear = 2026;
  static const _leapYear = 2028;
  static const _minAnchorDay = 1;
  static const _maxAnchorDay = 31;
  static const _defaultAnchorDay = 31;

  int _selectedYear = _commonYear;
  int _selectedAnchorDay = _defaultAnchorDay;
  bool _closingForScopeChange = false;

  /// Vérifie que le mode local, le profil, l'entreprise et la ferme unique autorisée sont toujours actifs.
  bool _isScopeStillActive() {
    if (!ref.read(canUseLocalRecurrencePreviewProvider)) return false;
    if (ref.read(demoUserProvider) != widget.userId) return false;
    final orgAsync = ref.read(currentOrganizationProvider);
    if (orgAsync.isLoading || orgAsync.hasError || orgAsync.value?.organization.id != widget.organizationId) {
      return false;
    }
    final scopeAsync = ref.read(farmScopeProvider);
    final singleFarm = scopeAsync.value?.single;
    if (scopeAsync.isLoading || scopeAsync.hasError || singleFarm == null) return false;
    return singleFarm.farm.id == widget.farm.farm.id && singleFarm.isManager;
  }

  void _closeIfScopeChanged() {
    if (_closingForScopeChange || !mounted || _isScopeStillActive()) return;
    _closingForScopeChange = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) Navigator.of(context).pop();
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(canUseLocalRecurrencePreviewProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(demoUserProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(currentOrganizationProvider, (_, _) => _closeIfScopeChanged());
    ref.listen(farmScopeProvider, (_, _) => _closeIfScopeChanged());

    final scopeActive = _isScopeStillActive();
    if (!scopeActive) {
      _closeIfScopeChanged();
      return const SizedBox.shrink();
    }

    final previewAsync = ref.watch(
      taskRecurrencePreviewProvider((
        organizationId: widget.organizationId,
        farmId: widget.farm.farm.id,
        year: _selectedYear,
        anchorDay: _selectedAnchorDay,
      )),
    );
    final theme = Theme.of(context);

    return AlertDialog(
      key: const Key('task-recurrence-preview-dialog'),
      title: const Text('Aperçu récurrence mensuelle'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Simulation locale en lecture seule (données fictives) — aucune tâche n’est créée.',
                key: const Key('task-recurrence-preview-notice'),
                style: theme.textTheme.bodySmall?.copyWith(color: FkColors.textMuted),
              ),
              const SizedBox(height: FkSpacing.sm + 4),
              InputDecorator(
                decoration: const InputDecoration(
                  labelText: 'Jour mensuel (1 à 31)',
                  isDense: true,
                  contentPadding: EdgeInsets.symmetric(horizontal: FkSpacing.sm + 4, vertical: FkSpacing.xs),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<int>(
                    key: const Key('recurrence-anchor-day-dropdown'),
                    value: _selectedAnchorDay,
                    isExpanded: true,
                    menuMaxHeight: 300,
                    items: [
                      for (var day = _minAnchorDay; day <= _maxAnchorDay; day++)
                        DropdownMenuItem<int>(
                          key: Key('recurrence-anchor-day-$day'),
                          value: day,
                          child: Text('Jour $day'),
                        ),
                    ],
                    onChanged: (day) {
                      if (day != null) setState(() => _selectedAnchorDay = day);
                    },
                  ),
                ),
              ),
              const SizedBox(height: FkSpacing.sm + 4),
              Wrap(
                spacing: FkSpacing.sm,
                runSpacing: FkSpacing.sm,
                children: [
                  ChoiceChip(
                    key: const Key('recurrence-year-2026'),
                    label: const Text('2026 (année commune)'),
                    selected: _selectedYear == _commonYear,
                    selectedColor: FkColors.forestSoft,
                    onSelected: (_) => setState(() => _selectedYear = _commonYear),
                  ),
                  ChoiceChip(
                    key: const Key('recurrence-year-2028'),
                    label: const Text('2028 (année bissextile)'),
                    selected: _selectedYear == _leapYear,
                    selectedColor: FkColors.forestSoft,
                    onSelected: (_) => setState(() => _selectedYear = _leapYear),
                  ),
                ],
              ),
              const SizedBox(height: FkSpacing.md),
              if (previewAsync.isLoading)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: FkSpacing.md),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (previewAsync.hasError || previewAsync.value == null)
                Text('Aperçu indisponible pour cette ferme.', style: theme.textTheme.bodyMedium)
              else
                _PreviewBody(preview: previewAsync.value!),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          key: const Key('task-recurrence-preview-close'),
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Fermer'),
        ),
      ],
    );
  }
}

class _PreviewBody extends StatelessWidget {
  const _PreviewBody({required this.preview});

  final TaskRecurrencePreview preview;

  bool get _februaryClamped => preview.occurrences.any((o) => o.month == 2 && o.clamped);

  String _noteFor(TaskRecurrenceOccurrence occurrence) {
    if (occurrence.month == 2 && occurrence.clamped) {
      return preview.isLeapYear
          ? 'Dernier jour de février (année bissextile)'
          : 'Dernier jour de février (année commune)';
    }
    if (occurrence.month == 3 && !occurrence.clamped && _februaryClamped) {
      return 'Retour au ${preview.anchorDay} mars (ancre conservée)';
    }
    if (occurrence.clamped) {
      return 'Ramené au dernier jour du mois';
    }
    return 'Jour d’ancre (${preview.anchorDay})';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final febClamped = _februaryClamped;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(preview.title, style: theme.textTheme.titleSmall),
        const SizedBox(height: 4),
        Text(
          '${preview.farmName} · Fuseau ${preview.timezone}',
          style: theme.textTheme.bodySmall?.copyWith(color: FkColors.textMuted),
        ),
        const SizedBox(height: FkSpacing.sm + 4),
        for (final occurrence in preview.occurrences)
          Padding(
            padding: const EdgeInsets.only(bottom: FkSpacing.sm),
            child: Container(
              key: Key('recurrence-occurrence-${occurrence.localDate}'),
              width: double.infinity,
              padding: const EdgeInsets.all(FkSpacing.sm + 2),
              decoration: BoxDecoration(
                color: occurrence.clamped || (occurrence.month == 3 && febClamped)
                    ? FkColors.forestSoft.withAlpha(90)
                    : null,
                border: Border.all(color: FkColors.border),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(child: Text(formatLocalDate(occurrence.localDate), style: theme.textTheme.titleSmall)),
                      Text(occurrence.localDate, style: theme.textTheme.bodySmall?.copyWith(color: FkColors.textMuted)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(_noteFor(occurrence), style: theme.textTheme.bodySmall),
                ],
              ),
            ),
          ),
      ],
    );
  }
}
