import { describe, expect, it } from 'vitest';
import { checkFixtureIntegrity, loadFixtures } from '../src/adapters/memory/fixtures.js';
import { FARM_CE, FARM_HT } from './helpers.js';

describe('données fictives', () => {
  it('respectent le schéma et les invariants relationnels', async () => {
    const data = await loadFixtures();
    expect(checkFixtureIntegrity(data)).toEqual([]);

    const membersByOrg = (orgId: string) =>
      new Set(data.memberships.filter((m) => m.organizationId === orgId).map((m) => m.userId));
    for (const task of data.tasks)
      expect(membersByOrg(task.organizationId).has(task.assigneeUserId)).toBe(true);
    for (const n of data.notifications)
      expect(membersByOrg(n.organizationId).has(n.recipientUserId)).toBe(true);
  });

  it('détectent une parcelle rattachée au terrain d’une autre ferme', async () => {
    const data = await loadFixtures();
    const plots = data.plots.map((p, i) => (i === 0 ? { ...p, farmId: FARM_CE } : p));
    expect(checkFixtureIntegrity({ ...data, plots }).join('\n')).toMatch(/terrain d’une autre ferme/);
  });

  it('détectent des parcelles dépassant la surface du terrain', async () => {
    const data = await loadFixtures();
    const plots = data.plots.map((p, i) => (i === 0 ? { ...p, surfaceHa: '6.5001' } : p));
    expect(checkFixtureIntegrity({ ...data, plots }).join('\n')).toMatch(/supérieures à sa surface/);
  });

  it('présentent au moins deux fermes à Madagascar, aux activités et employés distincts', async () => {
    const data = await loadFixtures();
    const ht = data.farms.find((f) => f.id === FARM_HT);
    const ce = data.farms.find((f) => f.id === FARM_CE);
    expect(ht?.timezone).toBe('Indian/Antananarivo');
    expect(ce?.timezone).toBe('Indian/Antananarivo');
    expect(ht?.activities).not.toEqual(ce?.activities);
    const workers = (farmId: string) =>
      new Set(
        data.farmAssignments
          .filter((a) => a.farmId === farmId && a.status === 'active')
          .map((a) => a.membershipId),
      );
    expect([...workers(FARM_HT)].some((m) => !workers(FARM_CE).has(m))).toBe(true);
    for (const farm of data.farms) if (farm.location) expect(farm.location.isExample).toBe(true);
  });

  it('n’utilisent aucune devise réelle et signalent les seuils d’exemple', async () => {
    const data = await loadFixtures();
    for (const org of data.organizations) expect(org.currencyCode).toBe('XTS');
    for (const rule of data.weatherRules) expect(rule.isExampleThreshold).toBe(true);
  });
});
