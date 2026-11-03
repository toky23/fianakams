import type { WeatherFailureReason, WeatherSnapshot } from './model.js';

/** Les coordonnées proviennent toujours de la fiche ferme ou terrain autorisée, jamais de la requête. */
export interface WeatherQuery {
  readonly latitude: string;
  readonly longitude: string;
  readonly timezone: string;
  readonly farmId: string;
  readonly landId: string | null;
}

export type WeatherProviderResult =
  | { readonly ok: true; readonly snapshot: WeatherSnapshot }
  | { readonly ok: false; readonly reason: WeatherFailureReason; readonly message: string };

/** Port indépendant du fournisseur. Les clés éventuelles restent côté serveur. */
export interface WeatherProvider {
  readonly id: string;
  fetch(query: WeatherQuery, now: Date): Promise<WeatherProviderResult>;
}

/** Aucun fournisseur réel choisi (couverture, licence, quotas et coût à vérifier) : réponse explicite. */
export const unconfiguredWeatherProvider: WeatherProvider = {
  id: 'unconfigured',
  async fetch() {
    return {
      ok: false,
      reason: 'provider_not_configured',
      message: 'Aucun fournisseur météo n’est encore configuré pour cet environnement.',
    };
  },
};

/**
 * Cache mémoire par coordonnées jusqu'à `expiresAt`, coalescence des requêtes
 * simultanées et délai maximal. Les échecs ne sont pas mis en cache.
 */
export function cachedWeatherProvider(
  inner: WeatherProvider,
  options: { timeoutMs: number; maxEntries?: number },
): WeatherProvider {
  const maxEntries = options.maxEntries ?? 500;
  const cache = new Map<string, WeatherProviderResult & { ok: true }>();
  const inFlight = new Map<string, Promise<WeatherProviderResult>>();

  const keyOf = (q: WeatherQuery) =>
    `${q.latitude},${q.longitude},${q.timezone},${q.farmId},${q.landId ?? ''}`;

  async function withTimeout(query: WeatherQuery, now: Date): Promise<WeatherProviderResult> {
    let timer: ReturnType<typeof setTimeout> | undefined;
    const timeout = new Promise<WeatherProviderResult>((resolve) => {
      timer = setTimeout(
        () =>
          resolve({ ok: false, reason: 'provider_error', message: 'Le fournisseur météo ne répond pas.' }),
        options.timeoutMs,
      );
    });
    try {
      return await Promise.race([
        inner.fetch(query, now).catch((): WeatherProviderResult => ({
          ok: false,
          reason: 'provider_error',
          message: 'Le fournisseur météo a renvoyé une erreur.',
        })),
        timeout,
      ]);
    } finally {
      clearTimeout(timer);
    }
  }

  return {
    id: inner.id,
    async fetch(query, now) {
      const key = keyOf(query);
      const cached = cache.get(key);
      if (cached && new Date(cached.snapshot.expiresAt) > now) return cached;
      const pending = inFlight.get(key);
      if (pending) return pending;
      const request = withTimeout(query, now).then((result) => {
        if (result.ok) {
          if (cache.size >= maxEntries) cache.delete(cache.keys().next().value as string);
          cache.set(key, result);
        }
        return result;
      });
      inFlight.set(key, request);
      try {
        return await request;
      } finally {
        inFlight.delete(key);
      }
    },
  };
}
