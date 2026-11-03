import { z } from 'zod';

export const UuidSchema = z.uuid({ error: 'Identifiant UUID attendu.' });

export const LocalDateSchema = z.iso.date({ error: 'Date au format AAAA-MM-JJ attendue.' });

export const TimestampSchema = z.iso.datetime({ error: 'Horodatage ISO 8601 UTC attendu.' });

export const DecimalStringSchema = z
  .string()
  .regex(/^\d+(\.\d+)?$/, 'Nombre décimal positif attendu (ex. 1.50).');

/** Surface en hectares : décimal exact, au plus 4 décimales, strictement positif et ≤ 100 000 ha. */
export const HectaresSchema = z
  .string()
  .regex(/^\d{1,6}(\.\d{1,4})?$/, 'Surface en hectares attendue (ex. 12.5, 4 décimales au plus).')
  .refine(
    (v) => Number(v) > 0 && Number(v) <= 100_000,
    'La surface doit être comprise entre 0 et 100 000 ha.',
  );

const coordinate = (max: number, label: string) =>
  z
    .string()
    .regex(/^-?\d{1,3}(\.\d{1,6})?$/, `${label} décimale attendue (6 décimales au plus).`)
    .refine((v) => Math.abs(Number(v)) <= max, `${label} hors limites.`);

export const GeoPointSchema = z.strictObject({
  latitude: coordinate(90, 'Latitude'),
  longitude: coordinate(180, 'Longitude'),
  /** Coordonnées d'exemple, non vérifiées sur le terrain. */
  isExample: z.boolean(),
});
export type GeoPoint = z.infer<typeof GeoPointSchema>;

export const OrganizationIdParamsSchema = z.object({ organizationId: UuidSchema });

export const FarmParamsSchema = z.object({ organizationId: UuidSchema, farmId: UuidSchema });
