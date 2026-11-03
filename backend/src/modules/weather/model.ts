import { z } from 'zod';
import { LocalDateSchema, TimestampSchema, UuidSchema } from '../../shared/schemas.js';
import { ActivitySchema } from '../farms/model.js';

/** Valeur mesurée ou prévue ; `null` quand le fournisseur ne la donne pas (jamais remplacée par zéro). */
const measure = z.number().nullable();

export const WEATHER_UNITS = {
  temperature: '°C',
  precipitation: 'mm',
  wind: 'km/h',
  humidity: '%',
  probability: '%',
} as const;

export const WeatherObservationSchema = z.strictObject({
  observedAt: TimestampSchema,
  temperatureC: measure,
  humidityPct: measure,
  windKmh: measure,
  precipitationMm: measure,
});

export const HourlyForecastSchema = z.strictObject({
  validAt: TimestampSchema,
  temperatureC: measure,
  humidityPct: measure,
  windKmh: measure,
  precipitationMm: measure,
  precipitationProbabilityPct: measure,
});
export type HourlyForecast = z.infer<typeof HourlyForecastSchema>;

export const DailyForecastSchema = z.strictObject({
  date: LocalDateSchema,
  temperatureMinC: measure,
  temperatureMaxC: measure,
  precipitationMm: measure,
  precipitationProbabilityPct: measure,
  windMaxKmh: measure,
});
export type DailyForecast = z.infer<typeof DailyForecastSchema>;

export interface WeatherSnapshot {
  readonly provider: { readonly id: string; readonly name: string; readonly attribution: string | null };
  readonly isDemo: boolean;
  readonly latitude: string;
  readonly longitude: string;
  readonly timezone: string;
  readonly fetchedAt: string;
  readonly issuedAt: string | null;
  /** Au-delà, la copie est périmée : évalué à l'affichage et à la génération d'alerte. */
  readonly expiresAt: string;
  readonly units: typeof WEATHER_UNITS;
  readonly observation: z.infer<typeof WeatherObservationSchema> | null;
  readonly hourly: readonly HourlyForecast[];
  readonly daily: readonly DailyForecast[];
}

export type WeatherFailureReason =
  'provider_not_configured' | 'provider_error' | 'quota_exceeded' | 'coverage_insufficient';

export type WeatherAvailability = 'available' | 'no_coordinates' | WeatherFailureReason;

export const WeatherVariableSchema = z.enum([
  'daily.precipitationMm',
  'daily.precipitationProbabilityPct',
  'daily.temperatureMaxC',
  'daily.temperatureMinC',
  'daily.windMaxKmh',
  'hourly.precipitationMm',
  'hourly.temperatureC',
  'hourly.windKmh',
]);
export type WeatherVariable = z.infer<typeof WeatherVariableSchema>;

export const WeatherRuleSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  farmId: UuidSchema,
  activity: ActivitySchema,
  label: z.string().min(1),
  variable: WeatherVariableSchema,
  operator: z.enum(['gte', 'gt', 'lte', 'lt']),
  threshold: z.number(),
  unit: z.string().min(1),
  horizonHours: z.number().int().min(1).max(240),
  minIntervalHours: z.number().int().min(0),
  status: z.enum(['draft', 'active', 'disabled']),
  validatedBy: UuidSchema.nullable(),
  validatedAt: TimestampSchema.nullable(),
  /** Seuil d'exemple fixé pour la démonstration, sans valeur agronomique ou vétérinaire. */
  isExampleThreshold: z.boolean(),
});
export type WeatherRule = z.infer<typeof WeatherRuleSchema>;

export interface WeatherSuggestion {
  /** Clé de déduplication : ferme, règle et début de la fenêtre de risque. */
  readonly id: string;
  readonly ruleId: string;
  readonly farmId: string;
  readonly activity: WeatherRule['activity'];
  readonly label: string;
  readonly variable: WeatherVariable;
  readonly operator: WeatherRule['operator'];
  readonly threshold: number;
  readonly unit: string;
  readonly forecastValue: number;
  readonly window: { readonly startDate: string; readonly endDate: string };
  readonly relatedTaskIds: readonly string[];
  readonly explanation: string;
  readonly isDemo: boolean;
  readonly isExampleThreshold: boolean;
  /** Suggestion à examiner : aucune tâche n'est déplacée ou annulée sans validation humaine. */
  readonly status: 'pending_review';
  readonly basedOn: { readonly providerId: string; readonly fetchedAt: string; readonly expiresAt: string };
}

export interface WeatherRulesRepository {
  listRules(organizationId: string, farmId: string): Promise<WeatherRule[]>;
}
