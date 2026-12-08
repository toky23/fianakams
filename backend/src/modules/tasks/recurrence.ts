import { createHash } from 'node:crypto';
import { z } from 'zod';
import { LocalDateSchema, UuidSchema } from '../../shared/schemas.js';
import { addDays, localDateIn } from '../../shared/time.js';
import { TaskActivitySchema, TaskSchema, type Task } from './model.js';

export const RecurrenceFrequencySchema = z.enum(['daily', 'weekly', 'monthly']);
export type RecurrenceFrequency = z.infer<typeof RecurrenceFrequencySchema>;

/** Plage d'années métier prise en charge par le moteur (évite les pièges Date.UTC 0..99 et Intl historique). */
export const MIN_RECURRENCE_YEAR = 1900;
export const MAX_RECURRENCE_YEAR = 9999;

/** Horizon maximal autorisé (en jours) pour borner la matérialisation quotidienne. */
export const MAX_HORIZON_DAYS = 366;

/**
 * Espace de noms UUID stable propre aux occurrences de tâches Fianakams, utilisé pour générer de vrais
 * UUIDv5 (RFC 9562 §5.5, SHA-1 sur espace de noms binaire + nom UTF-8).
 */
export const TASK_OCCURRENCE_NAMESPACE = '9f3a7b2c-4e1d-4a8b-9c6f-2d5e8a1b3c4d';

const ISO_DATE_RE = /^(\d{4})-(\d{2})-(\d{2})$/;
const SUPPORTED_IANA_TIMEZONES = new Set<string>([...Intl.supportedValuesOf('timeZone'), 'UTC']);

/** Vérifie qu'une chaîne est un identifiant de fuseau IANA reconnu (et non un simple décalage `+03:00`). */
export function isValidIanaTimezone(value: string): boolean {
  if (!value || /^[+-]\d{2}:?\d{2}$/.test(value)) return false;
  if (!SUPPORTED_IANA_TIMEZONES.has(value)) return false;
  try {
    new Intl.DateTimeFormat('en-CA', { timeZone: value });
    return true;
  } catch {
    return false;
  }
}

export const IanaTimezoneSchema = z
  .string()
  .min(1)
  .refine(isValidIanaTimezone, { message: 'Fuseau IANA valide attendu (ex. Indian/Antananarivo).' });

interface CivilDate {
  readonly year: number;
  readonly month: number;
  readonly day: number;
}

function parseStrictCivilDate(isoDate: string, label = 'Date civile'): CivilDate {
  const match = ISO_DATE_RE.exec(isoDate);
  if (!match) {
    throw new RangeError(`${label} invalide (format AAAA-MM-JJ attendu) : ${isoDate}`);
  }
  const year = Number(match[1]);
  const month = Number(match[2]);
  const day = Number(match[3]);
  if (year < MIN_RECURRENCE_YEAR || year > MAX_RECURRENCE_YEAR) {
    throw new RangeError(
      `${label} hors plage métier (${MIN_RECURRENCE_YEAR}..${MAX_RECURRENCE_YEAR}) : ${isoDate}`,
    );
  }
  if (month < 1 || month > 12 || day < 1 || day > daysInMonth(year, month)) {
    throw new RangeError(`${label} inexistante dans le calendrier : ${isoDate}`);
  }
  return { year, month, day };
}

export function isValidCivilDate(isoDate: string): boolean {
  try {
    parseStrictCivilDate(isoDate);
    return true;
  } catch {
    return false;
  }
}

const StrictLocalDateSchema = LocalDateSchema.refine(isValidCivilDate, {
  message: `Date civile valide attendue entre ${MIN_RECURRENCE_YEAR}-01-01 et ${MAX_RECURRENCE_YEAR}-12-31.`,
});

export const TaskSeriesSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  activity: TaskActivitySchema.nullable(),
  title: z.string().min(1),
  assigneeUserId: UuidSchema,
  priority: z.enum(['low', 'normal', 'high']),
  notes: TaskSchema.shape.notes,
  frequency: RecurrenceFrequencySchema,
  interval: z.number().int().min(1).default(1),
  timezone: IanaTimezoneSchema,
  startDate: StrictLocalDateSchema,
  endDate: StrictLocalDateSchema.nullable().optional(),
  /** Jours ISO de la semaine (1 = lundi .. 7 = dimanche) pour la fréquence hebdomadaire. */
  weekdays: z.array(z.number().int().min(1).max(7)).min(1).optional(),
  /** Jour d'ancre mensuel (1..31). Par défaut, jour de `startDate` ; jamais modifié par un mois court. */
  dayOfMonth: z.number().int().min(1).max(31).optional(),
  ruleVersion: z.number().int().min(1),
});
export type TaskSeries = z.infer<typeof TaskSeriesSchema>;

function formatIsoDate(year: number, month: number, day: number): string {
  return `${String(year).padStart(4, '0')}-${String(month).padStart(2, '0')}-${String(day).padStart(2, '0')}`;
}

/** Nombre de jours dans un mois civil (1..12) sur la plage métier 1900..9999, années bissextiles incluses. */
export function daysInMonth(year: number, month: number): number {
  if (!Number.isInteger(year) || year < MIN_RECURRENCE_YEAR || year > MAX_RECURRENCE_YEAR) {
    throw new RangeError(
      `Année hors plage métier (${MIN_RECURRENCE_YEAR}..${MAX_RECURRENCE_YEAR}) : ${year}`,
    );
  }
  if (!Number.isInteger(month) || month < 1 || month > 12) {
    throw new RangeError(`Mois invalide (1..12 attendu) : ${month}`);
  }
  return new Date(Date.UTC(year, month, 0)).getUTCDate();
}

/** Date civile mensuelle ramenée au dernier jour du mois si `anchorDay` n'existe pas dans ce mois. */
export function clampMonthlyDate(year: number, month: number, anchorDay: number): string {
  if (!Number.isInteger(anchorDay) || anchorDay < 1 || anchorDay > 31) {
    throw new RangeError(`Jour d'ancre mensuel invalide (1..31 attendu) : ${anchorDay}`);
  }
  return formatIsoDate(year, month, Math.min(anchorDay, daysInMonth(year, month)));
}

/** Jour ISO de la semaine (1 = lundi .. 7 = dimanche) pour une date civile `YYYY-MM-DD`. */
function isoWeekday(isoDate: string): number {
  const day = new Date(`${isoDate}T00:00:00.000Z`).getUTCDay();
  return day === 0 ? 7 : day;
}

/** Différence en jours civils (`b - a`). */
function diffDays(a: string, b: string): number {
  const msA = Date.parse(`${a}T00:00:00.000Z`);
  const msB = Date.parse(`${b}T00:00:00.000Z`);
  return Math.round((msB - msA) / 86_400_000);
}

function uuidToBytes(uuid: string): Buffer {
  return Buffer.from(uuid.replace(/-/g, ''), 'hex');
}

const NAMESPACE_BYTES = uuidToBytes(TASK_OCCURRENCE_NAMESPACE);

/**
 * Identifiant UUIDv5 déterministe (RFC 9562 §5.5 : SHA-1 sur espace de noms stable + nom UTF-8) fondé sur
 * la série, la version de règle et la date locale. Permet une création conditionnelle idempotente lors des
 * reprises du job quotidien.
 */
export function occurrenceId(seriesId: string, ruleVersion: number, localDate: string): string {
  const name = `fianakams:task-occurrence:${seriesId}:v${ruleVersion}:${localDate}`;
  const hash = createHash('sha1').update(NAMESPACE_BYTES).update(name, 'utf8').digest();
  const bytes = Uint8Array.from(hash.subarray(0, 16));
  bytes[6] = ((bytes[6] ?? 0) & 0x0f) | 0x50;
  bytes[8] = ((bytes[8] ?? 0) & 0x3f) | 0x80;
  const hex = Buffer.from(bytes).toString('hex');
  return `${hex.slice(0, 8)}-${hex.slice(8, 12)}-${hex.slice(12, 16)}-${hex.slice(16, 20)}-${hex.slice(20, 32)}`;
}

/**
 * Calcule les dates locales `YYYY-MM-DD` des occurrences d'une série dans la fenêtre `[windowStart, windowEnd]`
 * (bornes incluses), bornée par `[series.startDate, series.endDate]`.
 */
export function listOccurrenceDates(series: TaskSeries, windowStart: string, windowEnd: string): string[] {
  parseStrictCivilDate(windowStart, 'Début de fenêtre');
  parseStrictCivilDate(windowEnd, 'Fin de fenêtre');
  const start = parseStrictCivilDate(series.startDate, 'Date de début de série');
  if (series.endDate != null) {
    parseStrictCivilDate(series.endDate, 'Date de fin de série');
  }
  const interval = series.interval ?? 1;
  if (!Number.isInteger(interval) || interval < 1) {
    throw new RangeError(`Intervalle de récurrence invalide (entier >= 1 attendu) : ${interval}`);
  }

  const effectiveStart = windowStart > series.startDate ? windowStart : series.startDate;
  const effectiveEnd = series.endDate && series.endDate < windowEnd ? series.endDate : windowEnd;
  if (effectiveStart > effectiveEnd) return [];

  const dates: string[] = [];

  if (series.frequency === 'daily') {
    const offset = diffDays(series.startDate, effectiveStart);
    const firstStep = Math.ceil(offset / interval);
    for (let step = firstStep; ; step += 1) {
      const candidate = addDays(series.startDate, step * interval);
      if (candidate > effectiveEnd || !ISO_DATE_RE.test(candidate)) break;
      if (candidate >= effectiveStart) dates.push(candidate);
    }
    return dates;
  }

  if (series.frequency === 'weekly') {
    const allowedDays = new Set(series.weekdays ?? [isoWeekday(series.startDate)]);
    const startMonday = addDays(series.startDate, -(isoWeekday(series.startDate) - 1));
    const totalDays = diffDays(effectiveStart, effectiveEnd);
    for (let i = 0; i <= totalDays; i += 1) {
      const candidate = addDays(effectiveStart, i);
      if (!allowedDays.has(isoWeekday(candidate))) continue;
      const candidateMonday = addDays(candidate, -(isoWeekday(candidate) - 1));
      const weeksSinceStart = Math.round(diffDays(startMonday, candidateMonday) / 7);
      if (weeksSinceStart >= 0 && weeksSinceStart % interval === 0) {
        dates.push(candidate);
      }
    }
    return dates;
  }

  // Fréquence mensuelle : l'ancre (1..31) provient toujours de la règle, jamais d'une occurrence précédente.
  // Saut direct au premier mois pertinent pour éviter toute itération inutile sur une fenêtre distante.
  const effectiveStartParsed = parseStrictCivilDate(effectiveStart, 'Début effectif');
  const end = parseStrictCivilDate(effectiveEnd, 'Fin effective');
  const anchorDay = series.dayOfMonth ?? start.day;
  const startMonthIndex = start.year * 12 + (start.month - 1);
  const effectiveStartMonthIndex = effectiveStartParsed.year * 12 + (effectiveStartParsed.month - 1);
  const endMonthIndex = end.year * 12 + (end.month - 1);
  const monthOffset = Math.max(0, effectiveStartMonthIndex - startMonthIndex);
  const firstStep = Math.ceil(monthOffset / interval);
  const firstMonthIndex = startMonthIndex + firstStep * interval;

  for (let monthIndex = firstMonthIndex; monthIndex <= endMonthIndex; monthIndex += interval) {
    const year = Math.floor(monthIndex / 12);
    const month = (monthIndex % 12) + 1;
    const candidate = clampMonthlyDate(year, month, anchorDay);
    if (candidate >= effectiveStart && candidate <= effectiveEnd) {
      dates.push(candidate);
    }
  }
  return dates;
}

export interface MaterializeOptions {
  /** Instant courant ; converti en date civile dans le fuseau de la ferme (`series.timezone`). */
  readonly now: Date;
  /** Horizon en jours à partir de la date locale courante (30 jours par défaut, borné à `MAX_HORIZON_DAYS`). */
  readonly horizonDays?: number;
  /**
   * Identifiants d'occurrences déjà matérialisées en mémoire.
   * Attention : cette déduplication en mémoire ne garantit pas la concurrence DynamoDB ; en mode connecté,
   * une écriture atomique conditionnelle (`attribute_not_exists`) reste nécessaire lors de la persistance.
   */
  readonly existingTaskIds?: ReadonlySet<string>;
}

/**
 * Matérialise les occurrences à créer pour une série sur l'horizon borné à partir de la date locale de la
 * ferme. Autorité backend : identifiant UUIDv5 déterministe et création conditionnelle sans doublon.
 *
 * Note concurrence : le filtrage par `existingTaskIds` protège uniquement les reprises séquentielles en
 * mémoire ; l'intégration DynamoDB devra imposer une écriture atomique conditionnelle sur la clé d'occurrence.
 */
export function materializeSeriesOccurrences(series: TaskSeries, options: MaterializeOptions): Task[] {
  if (!isValidIanaTimezone(series.timezone)) {
    throw new RangeError(`Fuseau IANA invalide : ${series.timezone}`);
  }
  if (!(options.now instanceof Date) || Number.isNaN(options.now.getTime())) {
    throw new RangeError('Instant courant invalide.');
  }
  const horizonDays = options.horizonDays ?? 30;
  if (
    !Number.isFinite(horizonDays) ||
    !Number.isInteger(horizonDays) ||
    horizonDays < 0 ||
    horizonDays > MAX_HORIZON_DAYS
  ) {
    throw new RangeError(`Horizon invalide (entier entre 0 et ${MAX_HORIZON_DAYS} attendu) : ${horizonDays}`);
  }

  const windowStart = localDateIn(series.timezone, options.now);
  parseStrictCivilDate(windowStart, 'Date locale courante');
  const windowEnd = addDays(windowStart, horizonDays);
  parseStrictCivilDate(windowEnd, 'Fin de fenêtre');

  const dates = listOccurrenceDates(series, windowStart, windowEnd);

  const created: Task[] = [];
  for (const localDate of dates) {
    const id = occurrenceId(series.id, series.ruleVersion, localDate);
    if (options.existingTaskIds?.has(id)) continue;
    created.push({
      id,
      organizationId: series.organizationId,
      farmId: series.farmId,
      activity: series.activity,
      title: series.title,
      assigneeUserId: series.assigneeUserId,
      localDate,
      priority: series.priority,
      status: 'todo',
      ...(series.notes !== undefined ? { notes: series.notes } : {}),
    });
  }
  return created;
}
