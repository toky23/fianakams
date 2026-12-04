import 'package:flutter/material.dart';

import '../../../app/theme.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../domain/land_acquisition.dart';
import 'acquisition_views.dart';

/// Filtre de l'historique par démarche. Les valeurs possibles viennent uniquement des démarches
/// déjà fournies par la fiche ; aucun identifiant n'est jamais affiché.
@immutable
class FollowUpStepFilter {
  const FollowUpStepFilter._(this._kind, this.stepId);

  /// Toutes les relances, avec ou sans démarche.
  static const all = FollowUpStepFilter._(_Kind.all, null);

  /// Relances générales, sans démarche associée.
  static const general = FollowUpStepFilter._(_Kind.general, null);

  /// Relances liées à une démarche de la fiche.
  const FollowUpStepFilter.step(String this.stepId) : _kind = _Kind.step;

  final _Kind _kind;
  final String? stepId;

  @override
  bool operator ==(Object other) => other is FollowUpStepFilter && other._kind == _kind && other.stepId == stepId;

  @override
  int get hashCode => Object.hash(_kind, stepId);
}

enum _Kind { all, general, step }

/// Filtre sur la présence d'une date de suivi dans l'historique. Il ne qualifie jamais la date.
enum FollowUpDateFilter {
  all('Toutes'),
  withDate('Avec date de suivi'),
  withoutDate('Sans date de suivi');

  const FollowUpDateFilter(this.label);
  final String label;
}

/// Une relance sans démarche (`stepId` nul ou vide) est une relance générale.
bool isGeneralFollowUp(AcquisitionFollowUp f) => (f.stepId ?? '').isEmpty;

/// Une date de suivi vide ou blanche équivaut à une absence de date.
bool hasFollowUpDate(AcquisitionFollowUp f) => (f.nextFollowUpDate ?? '').trim().isNotEmpty;

/// Historique antéchronologique (date la plus récente d'abord, ordre fourni conservé à égalité),
/// puis filtres combinés par démarche ET par présence d'une date de suivi. Fonction pure :
/// aucune donnée n'est modifiée ni déduite.
@visibleForTesting
List<AcquisitionFollowUp> filterFollowUps(
  List<AcquisitionFollowUp> followUps, {
  FollowUpStepFilter step = FollowUpStepFilter.all,
  FollowUpDateFilter date = FollowUpDateFilter.all,
}) {
  final indexed = [for (var i = 0; i < followUps.length; i++) (i, followUps[i])]
    ..sort((a, b) {
      final byDate = b.$2.date.compareTo(a.$2.date);
      return byDate != 0 ? byDate : a.$1.compareTo(b.$1);
    });
  return [
    for (final (_, f) in indexed)
      if (_matchesStep(f, step) && _matchesDate(f, date)) f,
  ];
}

bool _matchesStep(AcquisitionFollowUp f, FollowUpStepFilter filter) => switch (filter._kind) {
  _Kind.all => true,
  _Kind.general => isGeneralFollowUp(f),
  _Kind.step => f.stepId == filter.stepId,
};

bool _matchesDate(AcquisitionFollowUp f, FollowUpDateFilter filter) => switch (filter) {
  FollowUpDateFilter.all => true,
  FollowUpDateFilter.withDate => hasFollowUpDate(f),
  FollowUpDateFilter.withoutDate => !hasFollowUpDate(f),
};

const followUpDateDisclaimer =
    'La date de suivi est une information saisie dans l’historique : elle n’indique ni qu’une relance '
    'est à faire, ni qu’elle est en retard. Aucune notification n’est créée et rien n’est modifié ici.';

class AcquisitionFollowUpsSection extends StatefulWidget {
  const AcquisitionFollowUpsSection({super.key, required this.detail});
  final LandAcquisitionDetail detail;

  @override
  State<AcquisitionFollowUpsSection> createState() => _AcquisitionFollowUpsSectionState();
}

class _AcquisitionFollowUpsSectionState extends State<AcquisitionFollowUpsSection> {
  FollowUpStepFilter _step = FollowUpStepFilter.all;
  FollowUpDateFilter _date = FollowUpDateFilter.all;

  /// Choix de démarche applicable : revient à « toutes » si la démarche n'est plus fournie par la fiche.
  FollowUpStepFilter get _effectiveStep {
    final id = _step.stepId;
    if (id == null || widget.detail.steps.any((s) => s.id == id)) return _step;
    return FollowUpStepFilter.all;
  }

  bool get _filtered => _effectiveStep != FollowUpStepFilter.all || _date != FollowUpDateFilter.all;

  void _reset() => setState(() {
    _step = FollowUpStepFilter.all;
    _date = FollowUpDateFilter.all;
  });

  @override
  Widget build(BuildContext context) {
    final detail = widget.detail;
    final theme = Theme.of(context);
    final stepLabels = {for (final s in detail.steps) s.id: s.label};
    final step = _effectiveStep;
    final visible = filterFollowUps(detail.followUps, step: step, date: _date);
    return FkSectionCard(
      title: 'Relances',
      subtitle: 'Les plus récentes d’abord',
      child: detail.followUps.isEmpty
          ? const EmptyView(title: 'Aucune relance', message: 'Aucune relance n’est enregistrée sur cette fiche.')
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Wrap(
                  spacing: FkSpacing.sm,
                  runSpacing: FkSpacing.xs,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    KeyedSubtree(
                      key: const Key('follow-up-step-filter'),
                      child: DropdownMenu<FollowUpStepFilter>(
                        key: ValueKey(step),
                        label: const Text('Démarche'),
                        initialSelection: step,
                        onSelected: (value) => setState(() => _step = value ?? FollowUpStepFilter.all),
                        dropdownMenuEntries: [
                          const DropdownMenuEntry(value: FollowUpStepFilter.all, label: 'Toutes les démarches'),
                          const DropdownMenuEntry(
                            value: FollowUpStepFilter.general,
                            label: 'Relances générales (sans démarche)',
                          ),
                          for (final s in detail.steps)
                            DropdownMenuEntry(value: FollowUpStepFilter.step(s.id), label: s.label),
                        ],
                      ),
                    ),
                    for (final value in FollowUpDateFilter.values)
                      ChoiceChip(
                        key: Key('follow-up-date-filter-${value.name}'),
                        label: Text(value.label),
                        visualDensity: VisualDensity.compact,
                        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        showCheckmark: false,
                        selected: _date == value,
                        onSelected: (_) => setState(() => _date = value),
                      ),
                    if (_filtered)
                      TextButton.icon(
                        key: const Key('follow-up-reset-filters'),
                        icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                        label: const Text('Réinitialiser les filtres'),
                        onPressed: _reset,
                      ),
                  ],
                ),
                const SizedBox(height: FkSpacing.sm),
                Text(
                  '${visible.length} relance(s) affichée(s) sur ${detail.followUps.length}',
                  key: const Key('follow-up-count'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: FkSpacing.xs),
                if (visible.isEmpty)
                  Column(
                    key: const Key('follow-up-no-match'),
                    children: [
                      const EmptyView(
                        title: 'Aucune relance ne correspond aux filtres',
                        message: 'Des relances existent sur cette fiche : modifiez ou réinitialisez les filtres.',
                        icon: Icons.filter_alt_off_outlined,
                      ),
                      OutlinedButton(
                        key: const Key('follow-up-show-all'),
                        onPressed: _reset,
                        child: const Text('Afficher toutes les relances'),
                      ),
                    ],
                  )
                else
                  for (final f in visible) _FollowUpTile(followUp: f, stepLabels: stepLabels),
                const SizedBox(height: FkSpacing.sm),
                const AcquisitionNotice(icon: Icons.info_outline, text: followUpDateDisclaimer),
              ],
            ),
    );
  }
}

class _FollowUpTile extends StatelessWidget {
  const _FollowUpTile({required this.followUp, required this.stepLabels});
  final AcquisitionFollowUp followUp;
  final Map<String, String> stepLabels;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final f = followUp;
    // Une démarche non fournie par la fiche n'est ni nommée ni identifiée.
    final stepText = isGeneralFollowUp(f)
        ? 'Relance générale (sans démarche)'
        : 'Démarche : ${stepLabels[f.stepId] ?? 'non disponible pour votre accès'}';
    final dateText = hasFollowUpDate(f)
        ? 'Date de suivi indiquée : ${formatLocalDate(f.nextFollowUpDate!.trim())}'
        : 'Sans date de suivi';
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: FkIconBadge(
        icon: isGeneralFollowUp(f) ? Icons.chat_bubble_outline : Icons.phone_callback_outlined,
        color: FkColors.info,
        size: 32,
      ),
      title: Text(f.action),
      subtitle: Text('${formatLocalDate(f.date)}\n$stepText\n$dateText', style: theme.textTheme.bodySmall),
      isThreeLine: true,
    );
  }
}
