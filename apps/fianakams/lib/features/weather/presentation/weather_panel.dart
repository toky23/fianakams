import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../app/theme.dart';
import '../../../core/domain/local_time.dart';
import '../../../core/ui/fk_card.dart';
import '../../../core/ui/formatters.dart';
import '../../../core/ui/state_views.dart';
import '../../../core/ui/status_badge.dart';
import '../../farms/domain/farm.dart';
import '../../farms/presentation/farm_providers.dart';
import '../data/weather_repository.dart';
import '../domain/weather.dart';

FkTone weatherTone(WeatherDisplayState state) => switch (state) {
  WeatherDisplayState.fresh => FkTone.success,
  WeatherDisplayState.demo => FkTone.info,
  WeatherDisplayState.stale => FkTone.warning,
  WeatherDisplayState.absent || WeatherDisplayState.unconfigured => FkTone.neutral,
  WeatherDisplayState.error => FkTone.danger,
};

String _measure(double? value, String unit) =>
    value == null ? 'non fournie' : '${NumberFormat.decimalPattern('fr').format(value)} $unit';

/// Météo extérieure d'un site (ferme ou terrain éloigné doté de ses coordonnées).
class WeatherPanel extends ConsumerStatefulWidget {
  const WeatherPanel({super.key, required this.farms});

  /// Fermes du périmètre ; en vue consolidée, l'utilisateur choisit le site.
  final List<MyFarm> farms;

  @override
  ConsumerState<WeatherPanel> createState() => _WeatherPanelState();
}

class _WeatherPanelState extends ConsumerState<WeatherPanel> {
  String? _farmId;
  String? _landId;

  @override
  Widget build(BuildContext context) {
    final farm = widget.farms.where((f) => f.farm.id == _farmId).firstOrNull ?? widget.farms.first;
    final lands = ref.watch(farmLandsProvider(farm.farm.id)).value ?? const <Land>[];
    final remoteLands = lands.where((l) => l.location != null).toList();
    final landId = remoteLands.any((l) => l.id == _landId) ? _landId : null;
    final site = WeatherSite(farm.farm.id, landId);

    return FkSectionCard(
      title: 'Météo extérieure',
      subtitle: 'Prévision par coordonnées · aide à l’anticipation, sans décision automatique',
      trailing: IconButton(
        tooltip: 'Actualiser la météo',
        icon: const Icon(Icons.refresh),
        onPressed: () => ref.invalidate(weatherProvider(site)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.farms.length > 1 || remoteLands.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: FkSpacing.sm + 4),
              child: Wrap(
                spacing: FkSpacing.sm,
                runSpacing: FkSpacing.sm,
                children: [
                  if (widget.farms.length > 1)
                    for (final f in widget.farms)
                      ChoiceChip(
                        label: Text(f.farm.name),
                        selected: f.farm.id == farm.farm.id && landId == null,
                        onSelected: (_) => setState(() {
                          _farmId = f.farm.id;
                          _landId = null;
                        }),
                      )
                  else
                    ChoiceChip(
                      label: const Text('Site de la ferme'),
                      selected: landId == null,
                      onSelected: (_) => setState(() => _landId = null),
                    ),
                  for (final land in remoteLands)
                    ChoiceChip(
                      avatar: const Icon(Icons.place_outlined, size: 16),
                      label: Text(land.name),
                      selected: land.id == landId,
                      onSelected: (_) => setState(() {
                        _farmId = farm.farm.id;
                        _landId = land.id;
                      }),
                    ),
                ],
              ),
            ),
          AsyncValueView(
            value: ref.watch(weatherProvider(site)),
            onRetry: () => ref.invalidate(weatherProvider(site)),
            data: (report) => _WeatherLive(report: report, farm: farm.farm),
          ),
        ],
      ),
    );
  }
}

/// Plus long délai d'une seule veille : au-delà, on se réveille puis on recalcule (certaines plateformes
/// plafonnent les durées de minuterie). Évite tout réveil périodique rapproché.
const _maxWakeDelay = Duration(days: 1);

/// Délai minimal d'un réarmement après réveil, pour interdire une boucle rapide si l'horloge recule.
const _minRearmDelay = Duration(seconds: 1);

/// Réévalue la péremption du rapport en mémoire sans appel réseau : une seule minuterie à usage unique,
/// armée à `expiresAt`, recalculée au retour au premier plan, annulée si le rapport change ou au démontage.
class _WeatherLive extends ConsumerStatefulWidget {
  const _WeatherLive({required this.report, required this.farm});
  final WeatherReport report;
  final Farm farm;

  @override
  ConsumerState<_WeatherLive> createState() => _WeatherLiveState();
}

class _WeatherLiveState extends ConsumerState<_WeatherLive> with WidgetsBindingObserver {
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _arm(first: true);
  }

  @override
  void didUpdateWidget(_WeatherLive oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.report, widget.report)) _arm(first: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Retour au premier plan : recalcul à partir du rapport en mémoire, sans nouvel appel.
    if (state == AppLifecycleState.resumed && mounted) {
      setState(() {});
      _arm(first: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  /// Arme (ou réarme) l'unique réveil à l'échéance. Aucun réveil sans copie ou si elle est déjà périmée.
  void _arm({required bool first}) {
    _timer?.cancel();
    _timer = null;
    final snapshot = widget.report.snapshot;
    if (snapshot == null) return;
    final now = ref.read(clockProvider)();
    if (widget.report.stateAt(now) == WeatherDisplayState.stale) return;
    var delay = snapshot.expiresAt.difference(now);
    if (delay.isNegative) return;
    if (!first && delay < _minRearmDelay) delay = _minRearmDelay;
    if (delay > _maxWakeDelay) delay = _maxWakeDelay;
    _timer = Timer(delay, _onWake);
  }

  void _onWake() {
    _timer = null;
    if (!mounted) return;
    setState(() {});
    _arm(first: false);
  }

  @override
  Widget build(BuildContext context) =>
      _WeatherBody(report: widget.report, farm: widget.farm, now: ref.watch(clockProvider)());
}

class _WeatherBody extends StatelessWidget {
  const _WeatherBody({required this.report, required this.farm, required this.now});
  final WeatherReport report;
  final Farm farm;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = report.stateAt(now);
    final snapshot = report.snapshot;
    final location = report.location;
    final muted = theme.textTheme.bodySmall;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: FkSpacing.sm,
          runSpacing: FkSpacing.xs,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            FkStatusBadge(label: state.label, tone: weatherTone(state)),
            if (snapshot != null && snapshot.isDemo && state != WeatherDisplayState.demo)
              const FkStatusBadge(label: 'Données fictives', tone: FkTone.info),
          ],
        ),
        const SizedBox(height: FkSpacing.sm),
        if (location != null)
          Text(
            'Point ${location.label}${location.isExample ? ' (exemple)' : ''} · '
            '${report.locationFromLand ? 'coordonnées du terrain' : 'coordonnées de la ferme'}',
            style: muted,
          ),
        if (snapshot != null) ...[
          Text(
            'Source : ${snapshot.providerName}${snapshot.attribution != null ? ' · ${snapshot.attribution}' : ''}',
            style: muted,
          ),
          Text(
            'Mise à jour ${formatAge(now.difference(snapshot.fetchedAt))} · '
            '${formatInstantIn(snapshot.timezone, snapshot.fetchedAt)}',
            style: muted,
          ),
          Text(
            'Valable jusqu’au ${formatInstantIn(snapshot.timezone, snapshot.expiresAt, withZone: false)}',
            style: muted,
          ),
        ],
        if (state == WeatherDisplayState.stale)
          const _Notice(
            icon: Icons.history_toggle_off,
            color: FkColors.warning,
            text:
                'Prévision périmée : à ne pas utiliser pour décider. Les suggestions sont suspendues '
                'jusqu’à une nouvelle mise à jour.',
          ),
        if (snapshot == null)
          _Notice(
            icon: state == WeatherDisplayState.absent ? Icons.location_off_outlined : Icons.cloud_off_outlined,
            color: state == WeatherDisplayState.error ? FkColors.danger : FkColors.neutral,
            text: switch (state) {
              WeatherDisplayState.absent =>
                'Aucune coordonnée n’est renseignée pour ce site : renseignez la position de la ferme ou du terrain.',
              WeatherDisplayState.unconfigured => 'Aucun fournisseur météo n’est configuré dans cet environnement.',
              _ => report.message ?? 'Météo indisponible pour le moment.',
            },
          ),
        if (snapshot?.observation case final observation?) ...[
          const SizedBox(height: FkSpacing.md),
          Text('Observation · ${formatAge(now.difference(observation.observedAt))}', style: theme.textTheme.titleSmall),
          const SizedBox(height: FkSpacing.xs),
          Wrap(
            spacing: FkSpacing.md,
            runSpacing: FkSpacing.xs,
            children: [
              _Metric(Icons.thermostat, 'Température', _measure(observation.temperatureC, '°C')),
              _Metric(Icons.water_drop_outlined, 'Humidité', _measure(observation.humidityPct, '%')),
              _Metric(Icons.air, 'Vent', _measure(observation.windKmh, 'km/h')),
              _Metric(Icons.umbrella_outlined, 'Pluie', _measure(observation.precipitationMm, 'mm')),
            ],
          ),
        ],
        if (snapshot != null) _HourlyForecastSection(report: report, snapshot: snapshot, now: now),
        if (snapshot != null && snapshot.daily.isNotEmpty) ...[
          const SizedBox(height: FkSpacing.md),
          Text('Prévisions journalières', style: theme.textTheme.titleSmall),
          const SizedBox(height: FkSpacing.xs),
          for (final day in snapshot.daily.where((d) => d.date.compareTo(localDateIn(snapshot.timezone, now)) >= 0))
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 2),
              child: Text(
                '${formatLocalDate(day.date)} : ${_measure(day.temperatureMinC, '°C')} à '
                '${_measure(day.temperatureMaxC, '°C')} · pluie ${_measure(day.precipitationMm, 'mm')} '
                '(${_measure(day.precipitationProbabilityPct, '%')}) · vent max ${_measure(day.windMaxKmh, 'km/h')}',
                style: theme.textTheme.bodyMedium,
              ),
            ),
        ],
        if (farm.activities.contains(Activity.poultry))
          const _Notice(
            icon: Icons.house_siding_outlined,
            color: FkColors.info,
            text:
                'Météo extérieure uniquement : elle ne mesure ni la température ni l’humidité à l’intérieur '
                'du poulailler, à relever séparément.',
          ),
        _Suggestions(suggestions: report.suggestionsAt(now)),
      ],
    );
  }
}

/// Prochaines heures : prévision (jamais une observation), au fuseau du site, masquée si la copie est périmée.
class _HourlyForecastSection extends StatelessWidget {
  const _HourlyForecastSection({required this.report, required this.snapshot, required this.now});
  final WeatherReport report;
  final WeatherSnapshot snapshot;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final state = report.stateAt(now);
    if (state != WeatherDisplayState.fresh && state != WeatherDisplayState.demo) return const SizedBox.shrink();
    final TimeZoneInfo zone;
    try {
      zone = timeZoneInfo(snapshot.timezone);
    } on ArgumentError {
      // Fuseau inconnu : aucun repli sur le fuseau de l'appareil, la section n'est pas affichée.
      return const SizedBox.shrink();
    }
    final theme = Theme.of(context);
    final slots = report.upcomingHourlyAt(now);
    final units = snapshot.units;
    final temperature = units['temperature'] ?? '°C';
    final humidity = units['humidity'] ?? '%';
    final wind = units['wind'] ?? 'km/h';
    final precipitation = units['precipitation'] ?? 'mm';
    final probability = units['probability'] ?? '%';

    final rows = <Widget>[];
    String? currentDate;
    for (final slot in slots) {
      final date = localDateIn(snapshot.timezone, slot.validAt);
      if (date != currentDate) {
        currentDate = date;
        rows.add(
          Padding(
            padding: EdgeInsets.only(top: rows.isEmpty ? 0 : FkSpacing.sm),
            child: Text(formatLocalDate(date), style: theme.textTheme.labelLarge, key: ValueKey('hourly-day-$date')),
          ),
        );
      }
      final time = localTimeIn(snapshot.timezone, slot.validAt);
      rows.add(
        Padding(
          padding: const EdgeInsets.only(top: FkSpacing.xs),
          child: Wrap(
            spacing: FkSpacing.md,
            runSpacing: FkSpacing.xs,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                time,
                style: theme.textTheme.titleSmall,
                key: ValueKey('hourly-time-${slot.validAt.toIso8601String()}'),
              ),
              _Metric(Icons.thermostat, 'Température', _measure(slot.temperatureC, temperature)),
              _Metric(Icons.water_drop_outlined, 'Humidité', _measure(slot.humidityPct, humidity)),
              _Metric(
                Icons.umbrella_outlined,
                'Pluie',
                slot.precipitationProbabilityPct == null
                    ? _measure(slot.precipitationMm, precipitation)
                    : '${_measure(slot.precipitationMm, precipitation)} '
                          '(probabilité ${_measure(slot.precipitationProbabilityPct, probability)})',
              ),
              _Metric(Icons.air, 'Vent', _measure(slot.windKmh, wind)),
            ],
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: FkSpacing.md),
        Text('Prochaines heures · prévision${snapshot.isDemo ? ' fictive' : ''}', style: theme.textTheme.titleSmall),
        Text('Heures en ${zone.label}', style: theme.textTheme.bodySmall),
        const SizedBox(height: FkSpacing.xs),
        if (rows.isEmpty)
          Text('Aucune prévision horaire disponible pour les prochaines heures.', style: theme.textTheme.bodyMedium)
        else
          ...rows,
      ],
    );
  }
}

class _Suggestions extends StatelessWidget {
  const _Suggestions({required this.suggestions});
  final List<WeatherSuggestion> suggestions;

  @override
  Widget build(BuildContext context) {
    if (suggestions.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: FkSpacing.md),
        Text('Suggestions à examiner', style: theme.textTheme.titleSmall),
        const SizedBox(height: FkSpacing.xs),
        for (final s in suggestions)
          Padding(
            padding: const EdgeInsets.only(top: FkSpacing.sm),
            child: Container(
              padding: const EdgeInsets.all(FkSpacing.sm + 4),
              decoration: BoxDecoration(
                border: Border.all(color: FkColors.border),
                borderRadius: BorderRadius.circular(FkRadius.control),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: FkSpacing.sm,
                    runSpacing: FkSpacing.xs,
                    children: [
                      const FkStatusBadge(label: 'À examiner', tone: FkTone.warning),
                      FkStatusBadge(label: s.activity.label, tone: FkTone.neutral, icon: Icons.label_outline),
                      if (s.isExampleThreshold) const FkStatusBadge(label: 'Seuil d’exemple', tone: FkTone.info),
                    ],
                  ),
                  const SizedBox(height: FkSpacing.sm),
                  Text(s.label, style: theme.textTheme.titleSmall),
                  const SizedBox(height: FkSpacing.xs),
                  Text(s.explanation, style: theme.textTheme.bodySmall),
                  const SizedBox(height: FkSpacing.xs),
                  Text(
                    '${s.relatedTaskIds.length} tâche(s) ouverte(s) concernée(s) · '
                    '${s.startDate == s.endDate ? formatLocalDate(s.startDate) : '${formatLocalDate(s.startDate)} → ${formatLocalDate(s.endDate)}'}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: FkSpacing.sm),
                  Wrap(
                    spacing: FkSpacing.sm,
                    runSpacing: FkSpacing.sm,
                    children: const [
                      Tooltip(
                        message: 'La replanification validée par un responsable arrive avec le module tâches.',
                        child: FilledButton.tonal(onPressed: null, child: Text('Replanifier (bientôt)')),
                      ),
                      Tooltip(
                        message: 'L’historique des suggestions ignorées arrive avec le module tâches.',
                        child: OutlinedButton(onPressed: null, child: Text('Ignorer (bientôt)')),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric(this.icon, this.label, this.value);
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '$label : $value',
      excludeSemantics: true,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: FkColors.teal),
          const SizedBox(width: 4),
          Flexible(child: Text(value, style: Theme.of(context).textTheme.bodyMedium)),
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.color, required this.text});
  final IconData icon;
  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: FkSpacing.sm + 4),
      child: Container(
        padding: const EdgeInsets.all(FkSpacing.sm + 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(FkRadius.control),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: color),
            const SizedBox(width: FkSpacing.sm),
            Expanded(
              child: Text(text, style: Theme.of(context).textTheme.bodySmall?.copyWith(color: FkColors.text)),
            ),
          ],
        ),
      ),
    );
  }
}
