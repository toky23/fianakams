import { describe, expect, it } from 'vitest';
import { createFixtureRepositories, loadFixtures } from '../src/adapters/memory/fixtures.js';
import { unavailableRepositories } from '../src/adapters/unavailable.js';
import { createApp } from '../src/app.js';
import { demoWeatherProvider } from '../src/modules/weather/demo-provider.js';
import { silentLogger } from '../src/shared/logger.js';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_CE,
  EMPLOYEE_HT,
  FARM_CE,
  FARM_HT,
  FIXED_NOW,
  MANAGER_HT_CE,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

const PLOT_HT_NORD = '00000000-0000-4000-8000-000000000501'; // a déjà le cycle actif 0601
const PLOT_HT_SUD = '00000000-0000-4000-8000-000000000502'; // sans cycle actif
const PLOT_CE_EST = '00000000-0000-4000-8000-000000000503'; // sur FARM_CE
const CYCLE_HT_ACTIVE = '00000000-0000-4000-8000-000000000601';

describe('Cycles culturaux d’une parcelle (API locale)', () => {
  it('droits de lecture et d’édition par rôle et ferme, aucune fuite inter-ferme ni inter-organisation', async () => {
    const { app } = await buildLocalApp();
    const nordCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_NORD}/cycles`);
    const sudCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`);

    // Lecture autorisée pour manager, employé de la ferme et admin.
    for (const userId of [MANAGER_HT_CE, EMPLOYEE_HT, ADMIN_A]) {
      const res = await call(app, nordCyclesPath, { userId });
      expect(res.status).toBe(200);
      const items = body(res).items as Array<{ id: string; status: string }>;
      expect(items.some((c) => c.id === CYCLE_HT_ACTIVE && c.status === 'active')).toBe(true);
    }

    // Lecture refusée (404 uniforme) pour employé d'une autre ferme, autre org, ou parcelle d'une autre ferme.
    expect((await call(app, nordCyclesPath, { userId: EMPLOYEE_CE })).status).toBe(404);
    expect((await call(app, nordCyclesPath, { userId: ADMIN_B })).status).toBe(404);
    expect(
      (await call(app, farmPath(FARM_HT, `plots/${PLOT_CE_EST}/cycles`), { userId: MANAGER_HT_CE })).status,
    ).toBe(404);

    // Employé de la ferme : édition (ouverture et clôture) interdite -> 403.
    const empOpen = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'emp-open-1' },
      body: { species: 'Maïs', variety: 'Local', plannedStartDate: '2026-11-01' },
    });
    expect(empOpen.status).toBe(403);

    const empClose = await call(app, `${nordCyclesPath}/${CYCLE_HT_ACTIVE}/close`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'emp-close-1' },
      body: { actualEndDate: '2026-11-15' },
    });
    expect(empClose.status).toBe(403);

    // Autre ferme / autre org : édition -> 404 (jamais 403 qui révélerait l'existence).
    const otherFarmOpen = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: EMPLOYEE_CE,
      headers: { 'idempotency-key': 'other-farm-open-1' },
      body: { species: 'Maïs', plannedStartDate: '2026-11-01' },
    });
    expect(otherFarmOpen.status).toBe(404);

    const otherOrgOpen = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: ADMIN_B,
      headers: { 'idempotency-key': 'other-org-open-1' },
      body: { species: 'Maïs', plannedStartDate: '2026-11-01' },
    });
    expect(otherOrgOpen.status).toBe(404);
    expect(
      (await call(app, farmPath(FARM_CE, `plots/${PLOT_CE_EST}/cycles`), { userId: EMPLOYEE_CE })).status,
    ).toBe(200);
  });

  it('ouverture, validation des dates cohérentes, clôture, historique conservé et nouveau cycle', async () => {
    const { app } = await buildLocalApp();
    const sudCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`);

    // Dates incohérentes à l'ouverture -> 400.
    const badEnd = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'bad-dates-1' },
      body: {
        species: 'Haricot',
        variety: 'Rouge',
        plannedStartDate: '2026-11-10',
        plannedEndDate: '2026-11-01',
      },
    });
    expect(badEnd.status).toBe(400);

    const badActualStart = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'bad-dates-2' },
      body: {
        species: 'Haricot',
        plannedStartDate: '2026-11-01',
        actualStartDate: '2026-11-20',
        plannedEndDate: '2026-11-15',
      },
    });
    expect(badActualStart.status).toBe(400);

    // Ouverture valide sur Parcelle Sud -> 201 + plot.activeCycleId mis à jour.
    const opened = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'open-sud-1' },
      body: {
        species: 'Haricot',
        variety: 'Rouge démo',
        plannedStartDate: '2026-11-01',
        actualStartDate: '2026-11-03',
        plannedEndDate: '2027-02-01',
      },
    });
    expect(opened.status).toBe(201);
    const cycle1 = body(opened) as { id: string; status: string; actualEndDate: string | null };
    expect(cycle1.status).toBe('active');
    expect(cycle1.actualEndDate).toBeNull();

    const plotsAfterOpen = await call(app, farmPath(FARM_HT, 'plots'), { userId: MANAGER_HT_CE });
    const sudAfterOpen = (
      body(plotsAfterOpen).items as Array<{ id: string; activeCycleId: string | null }>
    ).find((p) => p.id === PLOT_HT_SUD);
    expect(sudAfterOpen?.activeCycleId).toBe(cycle1.id);

    // Second cycle simultané refusé -> 409.
    const secondSimultaneous = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'open-sud-conflict' },
      body: {
        species: 'Maïs',
        plannedStartDate: '2026-11-05',
      },
    });
    expect(secondSimultaneous.status).toBe(409);

    // Clôture avec date antérieure au début réel -> 400.
    const badClose = await call(app, `${sudCyclesPath}/${cycle1.id}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'close-sud-bad-date' },
      body: { actualEndDate: '2026-11-02' },
    });
    expect(badClose.status).toBe(400);

    // Clôture valide -> 200 + plot.activeCycleId remis à null.
    const closed = await call(app, `${sudCyclesPath}/${cycle1.id}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'close-sud-1' },
      body: { actualEndDate: '2027-01-25' },
    });
    expect(closed.status).toBe(200);
    expect(body(closed).status).toBe('closed');
    expect(body(closed).actualEndDate).toBe('2027-01-25');

    // Rejeu idempotent de la clôture -> 200 ; clôture avec autre clé sur cycle déjà clos -> 409.
    const closeReplay = await call(app, `${sudCyclesPath}/${cycle1.id}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'close-sud-1' },
      body: { actualEndDate: '2027-01-25' },
    });
    expect(closeReplay.status).toBe(200);
    const closeAgain = await call(app, `${sudCyclesPath}/${cycle1.id}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'close-sud-2' },
      body: { actualEndDate: '2027-01-26' },
    });
    expect(closeAgain.status).toBe(409);

    // Ouverture d'un second cycle après clôture -> 201 ; historique conservé (actif en premier).
    const opened2 = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'open-sud-2' },
      body: {
        species: 'Maïs',
        variety: 'Jaune démo',
        plannedStartDate: '2027-02-10',
        actualStartDate: '2027-02-12',
      },
    });
    expect(opened2.status).toBe(201);
    const cycle2 = body(opened2) as { id: string };

    const historyRes = await call(app, sudCyclesPath, { userId: MANAGER_HT_CE });
    expect(historyRes.status).toBe(200);
    const history = body(historyRes).items as Array<{ id: string; status: string }>;
    expect(history).toHaveLength(2);
    expect(history[0]?.id).toBe(cycle2.id);
    expect(history[0]?.status).toBe('active');
    expect(history[1]?.id).toBe(cycle1.id);
    expect(history[1]?.status).toBe('closed');
  });

  it('concurrence & réessais : garantit un seul cycle actif sous requêtes simultanées et idempotence stricte', async () => {
    const { app } = await buildLocalApp();
    const sudCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`);

    // 5 requêtes simultanées avec clés distinctes -> 1 seule 201, 4 refus 409.
    const responses = await Promise.all(
      [1, 2, 3, 4, 5].map((i) =>
        call(app, sudCyclesPath, {
          method: 'POST',
          userId: MANAGER_HT_CE,
          headers: { 'idempotency-key': `concurrent-open-${i}` },
          body: {
            species: `Culture ${i}`,
            plannedStartDate: '2026-11-10',
          },
        }),
      ),
    );
    const createdCount = responses.filter((r) => r.status === 201).length;
    const conflictCount = responses.filter((r) => r.status === 409).length;
    expect(createdCount).toBe(1);
    expect(conflictCount).toBe(4);

    // Vérifie qu'un seul cycle actif existe réellement.
    const listRes = await call(app, sudCyclesPath, { userId: MANAGER_HT_CE });
    const items = body(listRes).items as Array<{ id: string; status: string; species: string }>;
    expect(items.filter((c) => c.status === 'active')).toHaveLength(1);

    // Clôture puis test de 4 réessais simultanés avec la MÊME Idempotency-Key.
    const activeId = items[0]?.id;
    if (!activeId) throw new Error('Cycle actif attendu');
    await call(app, `${sudCyclesPath}/${activeId}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'close-before-idem-race' },
      body: { actualEndDate: '2026-12-01' },
    });

    const retryRace = await Promise.all(
      [1, 2, 3, 4].map(() =>
        call(app, sudCyclesPath, {
          method: 'POST',
          userId: MANAGER_HT_CE,
          headers: { 'idempotency-key': 'same-idem-key-race' },
          body: {
            species: 'Manioc',
            variety: 'Doux',
            plannedStartDate: '2026-12-05',
          },
        }),
      ),
    );
    expect(retryRace.filter((r) => r.status === 201)).toHaveLength(1);
    expect(retryRace.filter((r) => r.status === 200)).toHaveLength(3);
    const uniqueIds = new Set(retryRace.map((r) => (body(r) as { id: string }).id));
    expect(uniqueIds.size).toBe(1);

    // Même clé avec un payload différent -> 409.
    const mismatched = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'same-idem-key-race' },
      body: {
        species: 'Patate douce',
        plannedStartDate: '2026-12-05',
      },
    });
    expect(mismatched.status).toBe(409);
  });

  it('chronologie : démarrage réel interdit avant dernière clôture réelle, même jour autorisé et historique sans date toléré', async () => {
    const data = await loadFixtures();
    // Ajoute un cycle historique clôturé sans date de clôture réelle connue sur Parcelle Sud.
    data.cropCycles.push({
      id: '00000000-0000-4000-8000-000000000699',
      organizationId: '00000000-0000-4000-8000-000000000001',
      farmId: FARM_HT,
      plotId: PLOT_HT_SUD,
      species: 'Riz ancien',
      variety: 'Archive',
      plannedStartDate: '2025-01-01',
      actualStartDate: '2025-01-02',
      plannedEndDate: '2025-05-01',
      actualEndDate: null,
      status: 'closed',
    });
    const app = createApp({
      mode: 'local',
      repositories: createFixtureRepositories(data),
      weather: demoWeatherProvider([]),
      logger: silentLogger,
      now: () => FIXED_NOW,
    });
    const sudCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`);

    // 1. Le cycle historique sans actualEndDate ne bloque pas l'ouverture d'un nouveau cycle.
    const c1 = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'chrono-open-1' },
      body: {
        species: 'Haricot',
        plannedStartDate: '2026-10-01',
        actualStartDate: '2026-10-02',
      },
    });
    expect(c1.status).toBe(201);
    const c1Id = (body(c1) as { id: string }).id;

    // Clôture réelle le 2026-11-15.
    const close1 = await call(app, `${sudCyclesPath}/${c1Id}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'chrono-close-1' },
      body: { actualEndDate: '2026-11-15' },
    });
    expect(close1.status).toBe(200);

    // 2. Nouveau cycle avec démarrage réel antérieur au 2026-11-15 -> 400.
    const tooEarly = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'chrono-open-too-early' },
      body: {
        species: 'Maïs',
        plannedStartDate: '2026-11-10',
        actualStartDate: '2026-11-14',
      },
    });
    expect(tooEarly.status).toBe(400);

    // 3. Nouveau cycle avec démarrage réel le MÊME JOUR (2026-11-15) -> 201 autorisé.
    const sameDay = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'chrono-open-same-day' },
      body: {
        species: 'Maïs',
        plannedStartDate: '2026-11-15',
        actualStartDate: '2026-11-15',
      },
    });
    expect(sameDay.status).toBe(201);
  });

  it('isolation par acteur : deux responsables réutilisant la même Idempotency-Key ne partagent pas leurs reçus', async () => {
    const { app } = await buildLocalApp();
    const sudCyclesPath = farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`);
    const sharedKey = 'shared-manager-key-001';

    // Ouverture par MANAGER_HT_CE -> 201.
    const first = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': sharedKey },
      body: { species: 'Soja', plannedStartDate: '2026-11-20' },
    });
    expect(first.status).toBe(201);
    const cycleId = (body(first) as { id: string }).id;

    // ADMIN_A réutilise la même Idempotency-Key avec le même payload -> 409 (ne reçoit pas le reçu de MANAGER_HT_CE).
    const secondActor = await call(app, sudCyclesPath, {
      method: 'POST',
      userId: ADMIN_A,
      headers: { 'idempotency-key': sharedKey },
      body: { species: 'Soja', plannedStartDate: '2026-11-20' },
    });
    expect(secondActor.status).toBe(409);

    // Clôture par MANAGER_HT_CE avec sharedCloseKey -> 200.
    const sharedCloseKey = 'shared-close-key-001';
    const closedByMgr = await call(app, `${sudCyclesPath}/${cycleId}/close`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': sharedCloseKey },
      body: { actualEndDate: '2026-12-20' },
    });
    expect(closedByMgr.status).toBe(200);

    // ADMIN_A réutilise sharedCloseKey -> 409 (cycle déjà clos, reçu isolé par acteur).
    const closedByAdmin = await call(app, `${sudCyclesPath}/${cycleId}/close`, {
      method: 'POST',
      userId: ADMIN_A,
      headers: { 'idempotency-key': sharedCloseKey },
      body: { actualEndDate: '2026-12-20' },
    });
    expect(closedByAdmin.status).toBe(409);
  });

  it('hors mode local (adaptateurs indisponibles), les routes cycles renvoient 501', async () => {
    const app = createApp({
      mode: 'aws',
      repositories: unavailableRepositories,
      weather: demoWeatherProvider([]),
      logger: silentLogger,
      now: () => FIXED_NOW,
    });
    const res = await call(app, farmPath(FARM_HT, `plots/${PLOT_HT_SUD}/cycles`), { userId: ADMIN_A });
    expect(res.status).toBe(501);
  });
});
