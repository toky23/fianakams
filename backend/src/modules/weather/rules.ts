import { addMinutes, localDateIn } from '../../shared/time.js';
import type { Task } from '../tasks/model.js';
import type { WeatherRule, WeatherSnapshot, WeatherSuggestion } from './model.js';

export type Freshness = 'fresh' | 'stale';

export function freshnessAt(snapshot: WeatherSnapshot, now: Date): Freshness {
  return new Date(snapshot.expiresAt) > now ? 'fresh' : 'stale';
}

const VARIABLE_LABELS: Record<WeatherRule['variable'], string> = {
  'daily.precipitationMm': 'pluie journalière',
  'daily.precipitationProbabilityPct': 'probabilité de pluie',
  'daily.temperatureMaxC': 'température extérieure maximale',
  'daily.temperatureMinC': 'température extérieure minimale',
  'daily.windMaxKmh': 'vent maximal',
  'hourly.precipitationMm': 'pluie horaire',
  'hourly.temperatureC': 'température extérieure',
  'hourly.windKmh': 'vent',
};

const OPERATOR_LABELS: Record<WeatherRule['operator'], string> = { gte: '≥', gt: '>', lte: '≤', lt: '<' };

const OPEN_STATUSES = new Set<Task['status']>(['todo', 'in_progress', 'submitted']);

function matches(rule: WeatherRule, value: number): boolean {
  switch (rule.operator) {
    case 'gte':
      return value >= rule.threshold;
    case 'gt':
      return value > rule.threshold;
    case 'lte':
      return value <= rule.threshold;
    case 'lt':
      return value < rule.threshold;
  }
}

/** Valeurs candidates dans l'horizon de la règle, par date locale. */
function candidates(
  rule: WeatherRule,
  snapshot: WeatherSnapshot,
  now: Date,
): { date: string; value: number }[] {
  const horizonEnd = addMinutes(now, rule.horizonHours * 60);
  const [scope, field] = rule.variable.split('.') as ['daily' | 'hourly', string];
  if (scope === 'daily') {
    const first = localDateIn(snapshot.timezone, now);
    const last = localDateIn(snapshot.timezone, horizonEnd);
    return snapshot.daily.flatMap((d) => {
      const value = (d as unknown as Record<string, number | null>)[field];
      return d.date >= first && d.date <= last && typeof value === 'number' ? [{ date: d.date, value }] : [];
    });
  }
  return snapshot.hourly.flatMap((h) => {
    const at = new Date(h.validAt);
    const value = (h as unknown as Record<string, number | null>)[field];
    return at >= now && at <= horizonEnd && typeof value === 'number'
      ? [{ date: localDateIn(snapshot.timezone, at), value }]
      : [];
  });
}

export interface RecentSuggestion {
  readonly id: string;
  readonly ruleId: string;
  readonly createdAt: string;
}

/**
 * Règles déterministes : seules les règles actives et validées par un responsable
 * s'appliquent, jamais sur une copie périmée. Le résultat est une liste de
 * suggestions à examiner ; aucune tâche n'est modifiée.
 */
export function evaluateWeatherRules(input: {
  readonly farmId: string;
  readonly rules: readonly WeatherRule[];
  readonly snapshot: WeatherSnapshot;
  readonly tasks: readonly Task[];
  readonly now: Date;
  readonly recent?: readonly RecentSuggestion[];
}): WeatherSuggestion[] {
  const { farmId, snapshot, now } = input;
  if (freshnessAt(snapshot, now) === 'stale') return [];
  const recent = input.recent ?? [];
  const suggestions: WeatherSuggestion[] = [];

  for (const rule of input.rules) {
    if (rule.farmId !== farmId || rule.status !== 'active' || !rule.validatedBy) continue;
    const hits = candidates(rule, snapshot, now).filter((c) => matches(rule, c.value));
    if (hits.length === 0) continue;

    const dates = [...new Set(hits.map((h) => h.date))].sort();
    const startDate = dates[0] as string;
    const endDate = dates[dates.length - 1] as string;
    const id = `${farmId}:${rule.id}:${startDate}`;
    const tooSoon = recent.some(
      (r) =>
        r.id === id ||
        (r.ruleId === rule.id &&
          now.getTime() - new Date(r.createdAt).getTime() < rule.minIntervalHours * 3_600_000),
    );
    if (tooSoon) continue;

    const values = hits.map((h) => h.value);
    const forecastValue = rule.operator.startsWith('g') ? Math.max(...values) : Math.min(...values);
    const relatedTaskIds = input.tasks
      .filter((t) => t.farmId === farmId && t.activity === rule.activity && OPEN_STATUSES.has(t.status))
      .filter((t) => t.localDate <= endDate)
      .map((t) => t.id);
    const period = startDate === endDate ? `le ${startDate}` : `du ${startDate} au ${endDate}`;
    const notes = [
      `Prévision de ${VARIABLE_LABELS[rule.variable]} : ${forecastValue} ${rule.unit} ${period} (seuil ${OPERATOR_LABELS[rule.operator]} ${rule.threshold} ${rule.unit}).`,
      'Suggestion à examiner par le responsable ; aucune tâche n’est déplacée ni annulée automatiquement.',
    ];
    if (rule.activity === 'poultry') {
      notes.push('Prévision extérieure : elle ne mesure pas les conditions à l’intérieur du poulailler.');
    }
    if (rule.isExampleThreshold) notes.push('Seuil d’exemple non validé agronomiquement ni vétérinairement.');
    if (snapshot.isDemo) notes.push('Données météo fictives.');

    suggestions.push({
      id,
      ruleId: rule.id,
      farmId,
      activity: rule.activity,
      label: rule.label,
      variable: rule.variable,
      operator: rule.operator,
      threshold: rule.threshold,
      unit: rule.unit,
      forecastValue,
      window: { startDate, endDate },
      relatedTaskIds,
      explanation: notes.join(' '),
      isDemo: snapshot.isDemo,
      isExampleThreshold: rule.isExampleThreshold,
      status: 'pending_review',
      basedOn: {
        providerId: snapshot.provider.id,
        fetchedAt: snapshot.fetchedAt,
        expiresAt: snapshot.expiresAt,
      },
    });
  }
  return suggestions;
}
