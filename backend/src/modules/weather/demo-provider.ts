import { z } from 'zod';
import { UuidSchema } from '../../shared/schemas.js';
import { addDays, addMinutes, localDateIn } from '../../shared/time.js';
import { WEATHER_UNITS, type WeatherSnapshot } from './model.js';
import type { WeatherProvider } from './provider.js';

const value = z.number().nullable();

/** Jeu de démonstration exprimé en décalages relatifs, matérialisé à l'instant de la requête. */
export const WeatherDemoEntrySchema = z.strictObject({
  id: UuidSchema,
  farmId: UuidSchema,
  landId: UuidSchema.nullable(),
  fetchedMinutesAgo: z.number().int().min(0),
  ttlMinutes: z.number().int().min(1),
  observation: z
    .strictObject({
      minutesAgo: z.number().int().min(0),
      temperatureC: value,
      humidityPct: value,
      windKmh: value,
      precipitationMm: value,
    })
    .nullable(),
  hourly: z.array(
    z.strictObject({
      inHours: z.number().int(),
      temperatureC: value,
      humidityPct: value,
      windKmh: value,
      precipitationMm: value,
      precipitationProbabilityPct: value,
    }),
  ),
  daily: z.array(
    z.strictObject({
      inDays: z.number().int(),
      temperatureMinC: value,
      temperatureMaxC: value,
      precipitationMm: value,
      precipitationProbabilityPct: value,
      windMaxKmh: value,
    }),
  ),
});
export type WeatherDemoEntry = z.infer<typeof WeatherDemoEntrySchema>;

export const DEMO_PROVIDER = {
  id: 'demo',
  name: 'Données météo fictives (démonstration)',
  attribution: null,
} as const;

export function materializeDemoSnapshot(
  entry: WeatherDemoEntry,
  site: { latitude: string; longitude: string; timezone: string },
  now: Date,
): WeatherSnapshot {
  const fetchedAt = addMinutes(now, -entry.fetchedMinutesAgo);
  const hourBase = new Date(fetchedAt);
  hourBase.setUTCMinutes(0, 0, 0);
  const baseDate = localDateIn(site.timezone, fetchedAt);
  return {
    provider: DEMO_PROVIDER,
    isDemo: true,
    latitude: site.latitude,
    longitude: site.longitude,
    timezone: site.timezone,
    fetchedAt: fetchedAt.toISOString(),
    issuedAt: null,
    expiresAt: addMinutes(fetchedAt, entry.ttlMinutes).toISOString(),
    units: WEATHER_UNITS,
    observation: entry.observation && {
      observedAt: addMinutes(now, -entry.observation.minutesAgo).toISOString(),
      temperatureC: entry.observation.temperatureC,
      humidityPct: entry.observation.humidityPct,
      windKmh: entry.observation.windKmh,
      precipitationMm: entry.observation.precipitationMm,
    },
    hourly: entry.hourly.map(({ inHours, ...values }) => ({
      validAt: addMinutes(hourBase, inHours * 60).toISOString(),
      ...values,
    })),
    daily: entry.daily.map(({ inDays, ...values }) => ({ date: addDays(baseDate, inDays), ...values })),
  };
}

/** Adaptateur fictif explicite, réservé au mode local : chaque site a sa propre série. */
export function demoWeatherProvider(entries: readonly WeatherDemoEntry[]): WeatherProvider {
  return {
    id: DEMO_PROVIDER.id,
    async fetch(query, now) {
      const entry = entries.find((e) => e.farmId === query.farmId && e.landId === query.landId);
      if (!entry) {
        return {
          ok: false,
          reason: 'coverage_insufficient',
          message: 'Aucune donnée de démonstration pour ce site.',
        };
      }
      return { ok: true, snapshot: materializeDemoSnapshot(entry, query, now) };
    },
  };
}
