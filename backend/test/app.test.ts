import { describe, expect, it } from 'vitest';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_CE,
  EMPLOYEE_HT,
  FARM_B,
  FARM_CE,
  FARM_HT,
  FARM_SO,
  MANAGER_HT_CE,
  MEMBER_A,
  ORG_A,
  ORG_B,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

interface PageBody<T = { id: string; organizationId: string; farmId: string }> {
  items: T[];
  nextCursor: string | null;
}

interface FarmsBody {
  items: Array<{ farm: { id: string; name: string }; access: { roles: string[]; financeAccess: string } }>;
  canConsolidate: boolean;
}

describe('application locale', () => {
  it('expose la santé du service sans authentification et signale le mode local', async () => {
    const { app } = await buildLocalApp();
    const response = await call(app, '/v1/health');
    expect(response.status).toBe(200);
    expect(body(response)).toMatchObject({ status: 'ok', mode: 'local' });
    expect(response.headers['x-request-id']).toBe('test-request');
  });

  it('refuse une route protégée sans identité (401)', async () => {
    const { app } = await buildLocalApp();
    const response = await call(app, '/v1/me/organizations');
    expect(response.status).toBe(401);
    expect(body(response)).toMatchObject({ code: 'UNAUTHENTICATED', requestId: 'test-request' });
  });

  it('ne liste que les entreprises dont l’utilisateur est membre, avec ses permissions', async () => {
    const { app } = await buildLocalApp();
    const a = body<{
      items: Array<{ organization: { id: string }; roles: string[]; permissions: string[] }>;
    }>(await call(app, '/v1/me/organizations', { userId: ADMIN_A }));
    expect(a.items.map((i) => i.organization.id)).toEqual([ORG_A]);
    expect(a.items[0]?.roles).toEqual(['admin', 'family_member']);
    expect(a.items[0]?.permissions).toContain('farms.consolidated');

    const b = body<{ items: Array<{ organization: { id: string } }> }>(
      await call(app, '/v1/me/organizations', { userId: ADMIN_B }),
    );
    expect(b.items.map((i) => i.organization.id)).toEqual([ORG_B]);
  });
});

describe('fermes et droits locaux', () => {
  it.each([
    [ADMIN_A, [FARM_CE, FARM_HT, FARM_SO], true],
    [MANAGER_HT_CE, [FARM_CE, FARM_HT], true],
    [MEMBER_A, [FARM_HT], false],
    [EMPLOYEE_HT, [FARM_HT], false],
    [EMPLOYEE_CE, [FARM_CE], false],
  ])('l’utilisateur %s voit uniquement ses fermes', async (userId, expected, consolidate) => {
    const { app } = await buildLocalApp();
    const farms = body<FarmsBody>(await call(app, `/v1/organizations/${ORG_A}/farms`, { userId }));
    expect(farms.items.map((i) => i.farm.id).sort()).toEqual([...expected].sort());
    expect(farms.canConsolidate).toBe(consolidate);
  });

  it('une affectation révoquée ne donne plus accès à la ferme', async () => {
    const { app } = await buildLocalApp();
    expect((await call(app, farmPath(FARM_CE), { userId: EMPLOYEE_HT })).status).toBe(404);
    expect((await call(app, farmPath(FARM_HT), { userId: EMPLOYEE_HT })).status).toBe(200);
  });

  it('les droits financiers restent distincts des droits d’exploitation', async () => {
    const { app } = await buildLocalApp();
    const farms = body<FarmsBody>(
      await call(app, `/v1/organizations/${ORG_A}/farms`, { userId: MANAGER_HT_CE }),
    );
    const access = Object.fromEntries(farms.items.map((i) => [i.farm.id, i.access]));
    expect(access[FARM_HT]).toEqual({ roles: ['manager'], financeAccess: 'view', viaOrganization: false });
    expect(access[FARM_CE]?.financeAccess).toBe('manage');
    const employee = body<FarmsBody>(
      await call(app, `/v1/organizations/${ORG_A}/farms`, { userId: EMPLOYEE_HT }),
    );
    expect(employee.items[0]?.access.financeAccess).toBe('none');
  });

  it.each(['plots', 'animal-batches', 'tasks', 'lands'])(
    'isole les %s entre fermes et entreprises (404 uniforme)',
    async (resource) => {
      const { app } = await buildLocalApp();
      const own = await call(app, farmPath(FARM_HT, resource), { userId: EMPLOYEE_HT });
      expect(own.status).toBe(200);
      for (const item of body<PageBody>(own).items) {
        expect(item.organizationId).toBe(ORG_A);
        expect(item.farmId).toBe(FARM_HT);
      }

      const otherFarm = await call(app, farmPath(FARM_CE, resource), { userId: EMPLOYEE_HT });
      const otherOrg = await call(app, farmPath(FARM_HT, resource), { userId: ADMIN_B });
      const foreignFarmInOrg = await call(app, farmPath(FARM_B, resource), { userId: ADMIN_A });
      const unknown = await call(app, farmPath('00000000-0000-4000-8000-0000000019ff', resource), {
        userId: ADMIN_A,
      });
      for (const response of [otherFarm, otherOrg, foreignFarmInOrg, unknown]) {
        expect(response.status).toBe(404);
        expect(body(response)).toEqual(body(unknown));
      }
    },
  );

  it('deux fermes ont des activités et des employés distincts', async () => {
    const { app } = await buildLocalApp();
    const members = async (farmId: string) =>
      body<PageBody<{ userId: string }>>(
        await call(app, farmPath(farmId, 'members'), { userId: MANAGER_HT_CE }),
      )
        .items.map((m) => m.userId)
        .sort();
    expect(await members(FARM_HT)).toEqual([MEMBER_A, EMPLOYEE_HT, MANAGER_HT_CE].sort());
    expect(await members(FARM_CE)).toEqual([MANAGER_HT_CE, EMPLOYEE_CE].sort());
  });

  it('seuls les responsables consultent les affectations (403)', async () => {
    const { app } = await buildLocalApp();
    const response = await call(app, farmPath(FARM_HT, 'members'), { userId: EMPLOYEE_HT });
    expect(response.status).toBe(403);
    expect(body(response)).toMatchObject({ code: 'FORBIDDEN' });
  });

  it('les terrains indiquent la surface exacte occupée par les parcelles', async () => {
    const { app } = await buildLocalApp();
    const lands = body<
      PageBody<{ name: string; surfaceHa: string; plotsSurfaceHa: string; remainingSurfaceHa: string }>
    >(await call(app, farmPath(FARM_HT, 'lands'), { userId: ADMIN_A })).items;
    expect(lands.find((l) => l.surfaceHa === '12.5')).toMatchObject({
      plotsSurfaceHa: '10.25',
      remainingSurfaceHa: '2.25',
    });
  });

  it('la vue consolidée n’inclut que les fermes autorisées', async () => {
    const { app } = await buildLocalApp();
    const path = `/v1/organizations/${ORG_A}/consolidated/overview`;
    const manager = body<{
      includedFarms: Array<{ id: string }>;
      landSurfaceHa: string;
      plotSurfaceHa: string;
    }>(await call(app, path, { userId: MANAGER_HT_CE }));
    expect(manager.includedFarms.map((f) => f.id).sort()).toEqual([FARM_CE, FARM_HT].sort());
    expect(manager.landSurfaceHa).toBe('23.55');
    expect(manager.plotSurfaceHa).toBe('19');

    const admin = body<{ includedFarms: unknown[]; landSurfaceHa: string }>(
      await call(app, path, { userId: ADMIN_A }),
    );
    expect(admin.includedFarms).toHaveLength(3);
    expect(admin.landSurfaceHa).toBe('26.55');

    expect((await call(app, path, { userId: EMPLOYEE_HT })).status).toBe(403);
  });

  it('ne renvoie que les notifications du destinataire sur ses fermes accessibles', async () => {
    const { app } = await buildLocalApp();
    const path = `/v1/organizations/${ORG_A}/notifications`;
    const employee = body<PageBody<{ title: string }>>(await call(app, path, { userId: EMPLOYEE_HT }));
    expect(employee.items.map((n) => n.title)).toEqual(['Nouvelle tâche : Ramasser les œufs']);
    expect(body<PageBody>(await call(app, path, { userId: ADMIN_A })).items).toHaveLength(2);
  });

  it('pagine avec un curseur opaque et un ordre stable', async () => {
    const { app } = await buildLocalApp();
    const path = farmPath(FARM_HT, 'tasks');
    const all = body<PageBody>(await call(app, path, { userId: ADMIN_A })).items.map((t) => t.id);
    const seen: string[] = [];
    let cursor: string | null = null;
    do {
      const query: Record<string, string> = cursor ? { limit: '1', cursor } : { limit: '1' };
      const page: PageBody = body<PageBody>(await call(app, path, { userId: ADMIN_A, query }));
      seen.push(...page.items.map((t) => t.id));
      cursor = page.nextCursor;
    } while (cursor);
    expect(seen).toEqual(all);
    expect(all).toHaveLength(3);
  });

  it.each([
    [{ limit: '0' }, 'limit'],
    [{ limit: '101' }, 'limit'],
    [{ limit: 'abc' }, 'limit'],
    [{ cursor: 'pas-un-curseur' }, 'cursor'],
  ])('rejette une pagination invalide %o (400)', async (query, field) => {
    const { app } = await buildLocalApp();
    const response = await call(app, farmPath(FARM_HT, 'plots'), { userId: ADMIN_A, query });
    expect(response.status).toBe(400);
    expect(body<{ fieldErrors: Record<string, string[]> }>(response).fieldErrors).toHaveProperty(field);
  });

  it('rejette des identifiants mal formés (400)', async () => {
    const { app } = await buildLocalApp();
    for (const path of [
      '/v1/organizations/pas-un-uuid/farms',
      `/v1/organizations/${ORG_A}/farms/pas-un-uuid/plots`,
    ]) {
      const response = await call(app, path, { userId: ADMIN_A });
      expect(response.status).toBe(400);
      expect(body(response)).toMatchObject({ code: 'VALIDATION_FAILED' });
    }
  });

  it('les anciennes listes sans ferme n’existent plus (404)', async () => {
    const { app } = await buildLocalApp();
    for (const resource of ['plots', 'tasks', 'animal-batches']) {
      expect((await call(app, `/v1/organizations/${ORG_A}/${resource}`, { userId: ADMIN_A })).status).toBe(
        404,
      );
    }
  });

  it('répond 404 sur une route inconnue', async () => {
    const { app } = await buildLocalApp();
    expect((await call(app, '/v1/inconnu')).status).toBe(404);
    expect((await call(app, '/v1/health', { method: 'POST' })).status).toBe(404);
  });
});
