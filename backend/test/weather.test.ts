import { describe, expect, it, vi } from 'vitest';
import { demoWeatherProvider, materializeDemoSnapshot } from '../src/modules/weather/demo-provider.js';
import type { WeatherRule, WeatherSnapshot } from '../src/modules/weather/model.js';
import {
  cachedWeatherProvider,
  unconfiguredWeatherProvider,
  type WeatherProvider,
} from '../src/modules/weather/provider.js';
import { evaluateWeatherRules, freshnessAt } from '../src/modules/weather/rules.js';
import {
  ADMIN_A,
  EMPLOYEE_HT,
  FARM_CE,
  FARM_HT,
  FARM_SO,
  FIXED_NOW,
  LAND_CE_REMOTE,
  LAND_HT_MAIN,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

interface WeatherBody {
  availability: string;
  freshness: string | null;
  location: { latitude: string; longitude: string; source: string; isExample: boolean } | null;
  snapshot: WeatherSnapshot | null;
  suggestions: Array<{
    ruleId: string;
    window: { startDate: string; endDate: string };
    relatedTaskIds: string[];
  }>;
}

const RULE_RAIN_HT = '00000000-0000-4000-8000-000000001401';
const RULE_HEAT_HT = '00000000-0000-4000-8000-000000001402';

describe('météo par ferme', () => {
  it('utilise les coordonnées de la ferme et marque les données fictives', async () => {
    const { app } = await buildLocalApp();
    const weather = body<WeatherBody>(await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A }));
    expect(weather).toMatchObject({ availability: 'available', freshness: 'fresh' });
    expect(weather.location).toEqual({
      latitude: '-18.7700',
      longitude: '47.5300',
      isExample: true,
      source: 'farm',
    });
    expect(weather.snapshot?.isDemo).toBe(true);
    expect(weather.snapshot?.provider.id).toBe('demo');
    expect(weather.snapshot?.daily[3]?.precipitationMm).toBeNull();
  });

  it('un terrain éloigné utilise ses propres coordonnées', async () => {
    const { app } = await buildLocalApp();
    const farm = body<WeatherBody>(await call(app, farmPath(FARM_CE, 'weather'), { userId: ADMIN_A }));
    const land = body<WeatherBody>(
      await call(app, farmPath(FARM_CE, 'weather'), { userId: ADMIN_A, query: { landId: LAND_CE_REMOTE } }),
    );
    expect(farm.location?.latitude).toBe('-18.1500');
    expect(land.location).toMatchObject({ latitude: '-18.0600', source: 'land' });
    expect(land.freshness).toBe('fresh');
  });

  it('une copie périmée reste affichable mais ne produit aucune suggestion actuelle', async () => {
    const { app } = await buildLocalApp();
    const weather = body<WeatherBody>(await call(app, farmPath(FARM_CE, 'weather'), { userId: ADMIN_A }));
    expect(weather.freshness).toBe('stale');
    expect(weather.snapshot).not.toBeNull();
    expect(weather.suggestions).toEqual([]);
  });

  it('signale l’absence de coordonnées sans erreur bloquante', async () => {
    const { app } = await buildLocalApp();
    const response = await call(app, farmPath(FARM_SO, 'weather'), { userId: ADMIN_A });
    expect(response.status).toBe(200);
    expect(body<WeatherBody>(response)).toMatchObject({
      availability: 'no_coordinates',
      snapshot: null,
      location: null,
    });
  });

  it('refuse un terrain d’une autre ferme et une ferme non affectée (404)', async () => {
    const { app } = await buildLocalApp();
    const query = { landId: LAND_CE_REMOTE };
    expect((await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A, query })).status).toBe(404);
    expect((await call(app, farmPath(FARM_CE, 'weather'), { userId: EMPLOYEE_HT })).status).toBe(404);
  });

  it('sans fournisseur configuré, l’état est explicite', async () => {
    const { app } = await buildLocalApp({ weather: () => unconfiguredWeatherProvider });
    const weather = body<WeatherBody>(await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A }));
    expect(weather).toMatchObject({
      availability: 'provider_not_configured',
      snapshot: null,
      suggestions: [],
    });
  });

  it('propose des suggestions à examiner depuis les règles validées uniquement', async () => {
    const { app } = await buildLocalApp();
    const weather = body<WeatherBody>(await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A }));
    expect(weather.suggestions.map((s) => s.ruleId)).toEqual([RULE_RAIN_HT, RULE_HEAT_HT]);
    expect(weather.suggestions[0]).toMatchObject({
      window: { startDate: '2026-11-03', endDate: '2026-11-03' },
      relatedTaskIds: ['00000000-0000-4000-8000-000000000802'],
      status: 'pending_review',
      isDemo: true,
    });
    expect(weather.suggestions[1]).toMatchObject({ window: { startDate: '2026-11-04' } });
    expect(JSON.stringify(weather.suggestions[1])).toContain(
      'ne mesure pas les conditions à l’intérieur du poulailler',
    );
  });

  it('ne modifie aucune tâche : les tâches restent identiques après évaluation', async () => {
    const { app } = await buildLocalApp();
    const before = body(await call(app, farmPath(FARM_HT, 'tasks'), { userId: ADMIN_A }));
    await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A });
    expect(body(await call(app, farmPath(FARM_HT, 'tasks'), { userId: ADMIN_A }))).toEqual(before);
  });
});

describe('règles météo déterministes', () => {
  async function context() {
    const { data } = await buildLocalApp();
    const entry = data.weatherDemo.find((e) => e.farmId === FARM_HT && e.landId === null);
    if (!entry) throw new Error('fixture');
    const snapshot = materializeDemoSnapshot(
      entry,
      { latitude: '-18.77', longitude: '47.53', timezone: 'Indian/Antananarivo' },
      FIXED_NOW,
    );
    const rules = data.weatherRules.filter((r) => r.farmId === FARM_HT);
    const tasks = data.tasks.filter((t) => t.farmId === FARM_HT);
    return { snapshot, rules, tasks };
  }

  it('déduplique par ferme, règle et fenêtre, et respecte le délai minimal', async () => {
    const { snapshot, rules, tasks } = await context();
    const first = evaluateWeatherRules({ farmId: FARM_HT, rules, snapshot, tasks, now: FIXED_NOW });
    const recent = first.map((s) => ({ id: s.id, ruleId: s.ruleId, createdAt: FIXED_NOW.toISOString() }));
    expect(evaluateWeatherRules({ farmId: FARM_HT, rules, snapshot, tasks, now: FIXED_NOW, recent })).toEqual(
      [],
    );
    const otherWindow = (hoursAgo: number) => [
      {
        id: 'fenetre-precedente',
        ruleId: RULE_RAIN_HT,
        createdAt: new Date(FIXED_NOW.getTime() - hoursAgo * 3_600_000).toISOString(),
      },
    ];
    const ruleIds = (hoursAgo: number) =>
      evaluateWeatherRules({
        farmId: FARM_HT,
        rules,
        snapshot,
        tasks,
        now: FIXED_NOW,
        recent: otherWindow(hoursAgo),
      }).map((s) => s.ruleId);
    expect(ruleIds(2)).toEqual([RULE_HEAT_HT]);
    expect(ruleIds(25)).toEqual([RULE_RAIN_HT, RULE_HEAT_HT]);
  });

  it('ignore les règles brouillon, désactivées ou non validées', async () => {
    const { snapshot, rules, tasks } = await context();
    const unvalidated: WeatherRule[] = rules.map((r) => ({ ...r, validatedBy: null }));
    expect(
      evaluateWeatherRules({ farmId: FARM_HT, rules: unvalidated, snapshot, tasks, now: FIXED_NOW }),
    ).toEqual([]);
    const disabled: WeatherRule[] = rules.map((r) => ({ ...r, status: 'disabled' }));
    expect(
      evaluateWeatherRules({ farmId: FARM_HT, rules: disabled, snapshot, tasks, now: FIXED_NOW }),
    ).toEqual([]);
  });

  it('ne traite jamais une valeur absente comme zéro', async () => {
    const { snapshot, rules, tasks } = await context();
    const rain = rules.find((r) => r.id === RULE_RAIN_HT);
    if (!rain) throw new Error('fixture');
    const lowRain: WeatherRule = { ...rain, operator: 'lte', threshold: 0.5, horizonHours: 96 };
    const result = evaluateWeatherRules({
      farmId: FARM_HT,
      rules: [lowRain],
      snapshot,
      tasks,
      now: FIXED_NOW,
    });
    expect(result[0]?.window).toEqual({ startDate: '2026-11-04', endDate: '2026-11-04' });
  });

  it('évalue la fraîcheur à l’instant demandé', async () => {
    const { snapshot } = await context();
    expect(freshnessAt(snapshot, FIXED_NOW)).toBe('fresh');
    expect(freshnessAt(snapshot, new Date(snapshot.expiresAt))).toBe('stale');
  });
});

describe('fournisseur météo mis en cache', () => {
  const query = {
    latitude: '-18.77',
    longitude: '47.53',
    timezone: 'Indian/Antananarivo',
    farmId: FARM_HT,
    landId: null,
  };

  it('coalesce les requêtes simultanées et met en cache jusqu’à expiration', async () => {
    const { data } = await buildLocalApp();
    const demo = demoWeatherProvider(data.weatherDemo);
    const fetch = vi.fn(demo.fetch);
    const provider = cachedWeatherProvider({ id: 'demo', fetch }, { timeoutMs: 1_000 });
    await Promise.all([provider.fetch(query, FIXED_NOW), provider.fetch(query, FIXED_NOW)]);
    await provider.fetch(query, FIXED_NOW);
    expect(fetch).toHaveBeenCalledTimes(1);
    await provider.fetch(query, new Date(FIXED_NOW.getTime() + 4 * 3_600_000));
    expect(fetch).toHaveBeenCalledTimes(2);
  });

  it('borne le délai et ne met pas les échecs en cache', async () => {
    const slow: WeatherProvider = { id: 'lent', fetch: () => new Promise(() => undefined) };
    const provider = cachedWeatherProvider(slow, { timeoutMs: 10 });
    expect(await provider.fetch(query, FIXED_NOW)).toMatchObject({ ok: false, reason: 'provider_error' });
    const failing = vi.fn(async () => {
      throw new Error('quota');
    });
    const flaky = cachedWeatherProvider({ id: 'instable', fetch: failing }, { timeoutMs: 100 });
    await flaky.fetch(query, FIXED_NOW);
    await flaky.fetch(query, FIXED_NOW);
    expect(failing).toHaveBeenCalledTimes(2);
  });

  it('les deux sites utilisent des séries distinctes', async () => {
    const { app } = await buildLocalApp();
    const ht = body<WeatherBody>(await call(app, farmPath(FARM_HT, 'weather'), { userId: ADMIN_A }));
    const htLand = await call(app, farmPath(FARM_HT, 'weather'), {
      userId: ADMIN_A,
      query: { landId: LAND_HT_MAIN },
    });
    const ce = body<WeatherBody>(await call(app, farmPath(FARM_CE, 'weather'), { userId: ADMIN_A }));
    expect(ht.snapshot?.latitude).not.toBe(ce.snapshot?.latitude);
    expect(body<WeatherBody>(htLand).location?.source).toBe('farm');
  });
});
