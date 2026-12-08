import { describe, expect, it } from 'vitest';
import { TaskSchema } from '../src/modules/tasks/model.js';
import {
  isValidIanaTimezone,
  listOccurrenceDates,
  MAX_HORIZON_DAYS,
  materializeSeriesOccurrences,
  occurrenceId,
  TaskSeriesSchema,
  type TaskSeries,
} from '../src/modules/tasks/recurrence.js';
import { UuidSchema } from '../src/shared/schemas.js';
import { FARM_HT, MANAGER_HT_CE, ORG_A } from './helpers.js';

function makeSeries(overrides: Partial<TaskSeries> = {}): TaskSeries {
  return TaskSeriesSchema.parse({
    id: '00000000-0000-4000-8000-00000000d001',
    organizationId: ORG_A,
    farmId: FARM_HT,
    activity: 'crops',
    title: 'Relevé mensuel de fin de mois',
    assigneeUserId: MANAGER_HT_CE,
    priority: 'normal',
    frequency: 'monthly',
    interval: 1,
    timezone: 'Indian/Antananarivo',
    startDate: '2026-01-31',
    ruleVersion: 1,
    ...overrides,
  });
}

describe('récurrence mensuelle des tâches en fin de mois', () => {
  it('ancre au 31 : génère le 28 février en année normale puis revient au 31 mars sans report d’ancre', () => {
    const series = makeSeries({ startDate: '2026-01-31' });

    const dates = listOccurrenceDates(series, '2026-01-01', '2026-05-31');

    expect(dates).toEqual(['2026-01-31', '2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31']);
  });

  it('ancre au 31 : génère le 29 février en année bissextile puis revient au 31 mars sans report d’ancre', () => {
    const series = makeSeries({ startDate: '2028-01-31' });

    const dates = listOccurrenceDates(series, '2028-01-01', '2028-05-31');

    expect(dates).toEqual(['2028-01-31', '2028-02-29', '2028-03-31', '2028-04-30', '2028-05-31']);
  });

  it('ne crée jamais de double occurrence en cas de génération répétée (année normale et bissextile)', () => {
    for (const [startDate, expectedFeb, expectedMar, runs] of [
      [
        '2026-01-31',
        '2026-02-28',
        '2026-03-31',
        [
          new Date('2026-02-01T06:00:00.000Z'),
          new Date('2026-02-15T06:00:00.000Z'),
          new Date('2026-02-28T06:00:00.000Z'),
          new Date('2026-02-28T18:00:00.000Z'),
          new Date('2026-03-01T06:00:00.000Z'),
          new Date('2026-03-15T06:00:00.000Z'),
        ],
      ],
      [
        '2028-01-31',
        '2028-02-29',
        '2028-03-31',
        [
          new Date('2028-02-01T06:00:00.000Z'),
          new Date('2028-02-15T06:00:00.000Z'),
          new Date('2028-02-29T06:00:00.000Z'),
          new Date('2028-02-29T18:00:00.000Z'),
          new Date('2028-03-01T06:00:00.000Z'),
          new Date('2028-03-15T06:00:00.000Z'),
        ],
      ],
    ] as const) {
      const series = makeSeries({ startDate });
      const storedIds = new Set<string>();
      const materialized = [];

      for (const now of runs) {
        const batch = materializeSeriesOccurrences(series, {
          now,
          horizonDays: 30,
          existingTaskIds: storedIds,
        });
        for (const task of batch) {
          TaskSchema.parse(task);
          storedIds.add(task.id);
          materialized.push(task);
        }
      }

      expect(materialized.map((t) => t.localDate)).toEqual([expectedFeb, expectedMar]);
      expect(new Set(materialized.map((t) => t.id)).size).toBe(2);
      expect(materialized.map((t) => t.id)).toEqual([
        occurrenceId(series.id, series.ruleVersion, expectedFeb),
        occurrenceId(series.id, series.ruleVersion, expectedMar),
      ]);
    }
  });

  it('applique la date locale du fuseau de la ferme plutôt que UTC (y compris bascule de fuseau et DST)', () => {
    // 2026-02-27T21:30Z = 2026-02-28 00:30 à Madagascar (UTC+3), encore le 27 février en UTC.
    const instant = new Date('2026-02-27T21:30:00.000Z');
    const farmMada = makeSeries({ timezone: 'Indian/Antananarivo', startDate: '2026-01-31' });
    const farmUtc = makeSeries({ timezone: 'UTC', startDate: '2026-01-31' });
    const farmNy = makeSeries({ timezone: 'America/New_York', startDate: '2026-01-31' });

    expect(
      materializeSeriesOccurrences(farmMada, { now: instant, horizonDays: 0 }).map((t) => t.localDate),
    ).toEqual(['2026-02-28']);
    expect(materializeSeriesOccurrences(farmUtc, { now: instant, horizonDays: 0 })).toEqual([]);
    expect(materializeSeriesOccurrences(farmNy, { now: instant, horizonDays: 0 })).toEqual([]);

    // 2026-02-28T21:30Z = 2026-03-01 00:30 à Madagascar : l'horizon 30 jours atteint le 31 mars.
    const marchBoundary = new Date('2026-02-28T21:30:00.000Z');
    expect(
      materializeSeriesOccurrences(farmMada, { now: marchBoundary, horizonDays: 30 }).map((t) => t.localDate),
    ).toEqual(['2026-03-31']);

    // Changement d'heure d'été en Europe/Paris (2026-03-29) : le 31 mars reste stable.
    const farmParis = makeSeries({ timezone: 'Europe/Paris', startDate: '2026-01-31' });
    expect(
      materializeSeriesOccurrences(farmParis, {
        now: new Date('2026-03-28T22:30:00.000Z'),
        horizonDays: 5,
      }).map((t) => t.localDate),
    ).toEqual(['2026-03-31']);
  });

  it('gère un intervalle mensuel > 1, une fin de série et une fenêtre distante', () => {
    const quarterly = makeSeries({
      startDate: '2025-11-30',
      dayOfMonth: 31,
      interval: 3,
      endDate: '2026-06-30',
    });
    expect(listOccurrenceDates(quarterly, '2025-11-01', '2026-12-31')).toEqual([
      '2025-11-30',
      '2026-02-28',
      '2026-05-31',
    ]);

    // Fin de série antérieure au début : aucune occurrence.
    const emptyRange = makeSeries({ startDate: '2026-03-31', endDate: '2026-02-28' });
    expect(listOccurrenceDates(emptyRange, '2026-01-01', '2026-12-31')).toEqual([]);

    // Fenêtre distante : série démarrée en 1900, fenêtre en 2026.
    const distant = makeSeries({ startDate: '1900-01-31', interval: 1 });
    expect(listOccurrenceDates(distant, '2026-02-01', '2026-04-30')).toEqual([
      '2026-02-28',
      '2026-03-31',
      '2026-04-30',
    ]);
  });

  it('conserve un comportement sans régression sur les fréquences quotidienne et hebdomadaire', () => {
    const daily = makeSeries({
      frequency: 'daily',
      interval: 2,
      startDate: '2026-02-26',
      endDate: '2026-03-04',
    });
    expect(listOccurrenceDates(daily, '2026-02-26', '2026-03-10')).toEqual([
      '2026-02-26',
      '2026-02-28',
      '2026-03-02',
      '2026-03-04',
    ]);

    // 2026-02-02 est un lundi (jour ISO 1). Lundi + jeudi toutes les 2 semaines.
    const weekly = makeSeries({
      frequency: 'weekly',
      interval: 2,
      startDate: '2026-02-02',
      weekdays: [1, 4],
    });
    expect(listOccurrenceDates(weekly, '2026-02-01', '2026-02-28')).toEqual([
      '2026-02-02',
      '2026-02-05',
      '2026-02-16',
      '2026-02-19',
    ]);
  });

  it('génère un véritable UUIDv5 déterministe et distinct selon la version de règle', () => {
    const series = makeSeries({ startDate: '2026-01-31', ruleVersion: 1 });
    const idV1 = occurrenceId(series.id, 1, '2026-03-31');
    const idV2 = occurrenceId(series.id, 2, '2026-03-31');

    expect(UuidSchema.safeParse(idV1).success).toBe(true);
    expect(idV1).toMatch(/^[0-9a-f]{8}-[0-9a-f]{4}-5[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/);
    expect(idV1).toBe(occurrenceId(series.id, 1, '2026-03-31'));
    expect(idV1).not.toBe(idV2);
  });

  it('valide les bornes métier (1900..9999), rejette les dates civiles et fuseaux IANA invalides, et borne l’horizon', () => {
    // Bornes 1900 (non bissextile) et 9999 acceptées.
    const earliest = makeSeries({ startDate: '1900-01-31' });
    expect(listOccurrenceDates(earliest, '1900-01-01', '1900-03-31')).toEqual([
      '1900-01-31',
      '1900-02-28',
      '1900-03-31',
    ]);
    const latest = makeSeries({ startDate: '9999-12-31' });
    expect(listOccurrenceDates(latest, '9999-12-01', '9999-12-31')).toEqual(['9999-12-31']);

    // Dates civiles invalides ou hors plage 1900..9999 rejetées.
    for (const badDate of ['2026-02-30', '2026-13-01', '1899-12-31', '0050-01-01', 'not-a-date']) {
      expect(() => makeSeries({ startDate: badDate })).toThrow();
      expect(() => listOccurrenceDates(earliest, badDate, '2026-03-31')).toThrow(RangeError);
    }

    // Fuseaux IANA invalides et simples décalages numériques rejetés.
    for (const badTz of ['Invalid/Zone', '+03:00', '-05:00', 'UTC+3', '']) {
      expect(isValidIanaTimezone(badTz)).toBe(false);
      expect(() => makeSeries({ timezone: badTz })).toThrow();
    }

    // Horizons non finis, négatifs, non entiers, hors borne ou débordant YYYY-MM-DD rejetés.
    const validSeries = makeSeries({ startDate: '2026-01-31' });
    for (const badHorizon of [Number.NaN, Number.POSITIVE_INFINITY, -1, 1.5, MAX_HORIZON_DAYS + 1]) {
      expect(() =>
        materializeSeriesOccurrences(validSeries, {
          now: new Date('2026-02-01T00:00:00.000Z'),
          horizonDays: badHorizon,
        }),
      ).toThrow(RangeError);
    }

    // Débordement au-delà de 9999-12-31 rejeté proprement.
    expect(() =>
      materializeSeriesOccurrences(latest, {
        now: new Date('9999-12-30T00:00:00.000Z'),
        horizonDays: 5,
      }),
    ).toThrow(RangeError);
  });
});
