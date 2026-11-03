import { describe, expect, it } from 'vitest';
import { summarizeAcquisitionFinances } from '../src/modules/acquisitions/finance.js';
import type { BusinessDocument, Settlement } from '../src/modules/finance/ledger.js';
import {
  ADMIN_A,
  EMPLOYEE_HT,
  FARM_HT,
  MANAGER_HT_CE,
  MEMBER_A,
  ORG_A,
  body,
  buildLocalApp,
  call,
} from './helpers.js';

const ACQ_PARTIAL = '00000000-0000-4000-8000-000000001501';
const ACQ_PAID = '00000000-0000-4000-8000-000000001502';
const ACQ_CENTRAL = '00000000-0000-4000-8000-000000001503';
const base = `/v1/organizations/${ORG_A}/land-acquisitions`;

interface ListBody {
  items: Array<{
    id: string;
    status: string;
    destinationFarm: { id: string } | null;
    progress: { percentDone: number; blockedSteps: number; overdueSteps: number; nextDueDate: string | null };
    sellerPayment: { status: string; remainingMinor: number } | null;
  }>;
}

interface Summary {
  agreedPriceMinor: number | null;
  agreementVersion: number | null;
  priceHistory: unknown[];
  seller: { paidNetMinor: number; remainingMinor: number; overpaidMinor: number; status: string };
  fees: { validatedMinor: number; paidNetMinor: number; draftMinor: number };
  totalCommittedMinor: number;
  totalPaidNetMinor: number;
  memberAdvances: { advancedMinor: number; reimbursedMinor: number; outstandingMinor: number };
  refundsReceivedMinor: number;
}

const ids = (b: ListBody) => b.items.map((i) => i.id).sort();

describe('acquisitions foncières — droits', () => {
  it.each([
    [ADMIN_A, [ACQ_PARTIAL, ACQ_PAID, ACQ_CENTRAL]],
    [MANAGER_HT_CE, [ACQ_PARTIAL, ACQ_PAID]],
    [MEMBER_A, [ACQ_PARTIAL, ACQ_CENTRAL]],
    [EMPLOYEE_HT, []],
  ])('l’utilisateur %s ne voit que les dossiers autorisés', async (userId, expected) => {
    const { app } = await buildLocalApp();
    expect(ids(body<ListBody>(await call(app, base, { userId })))).toEqual([...expected].sort());
  });

  it('un dossier inaccessible répond 404, y compris sa synthèse financière', async () => {
    const { app } = await buildLocalApp();
    for (const path of [`${base}/${ACQ_PAID}`, `${base}/${ACQ_PAID}/financial-summary`]) {
      expect((await call(app, path, { userId: MEMBER_A })).status).toBe(404);
      expect((await call(app, path, { userId: EMPLOYEE_HT })).status).toBe(404);
    }
    expect((await call(app, `${base}/${ACQ_CENTRAL}`, { userId: MANAGER_HT_CE })).status).toBe(404);
  });

  it('masque contacts et pièces sensibles sans droit documentaire', async () => {
    const { app } = await buildLocalApp();
    type Detail = {
      parties: Array<{ contact: string | null; contactRestricted: boolean }>;
      documents: Array<{ title: string | null; restricted: boolean; accessLevel: string }>;
    };
    const manager = body<Detail>(await call(app, `${base}/${ACQ_PARTIAL}`, { userId: MANAGER_HT_CE }));
    expect(manager.parties.every((p) => p.contact === null && p.contactRestricted)).toBe(true);
    for (const d of manager.documents) expect(d.restricted).toBe(d.accessLevel === 'sensitive');
    expect(JSON.stringify(manager)).not.toContain('Promesse de vente');
    expect(JSON.stringify(manager)).not.toContain('+261');

    const admin = body<Detail>(await call(app, `${base}/${ACQ_PARTIAL}`, { userId: ADMIN_A }));
    expect(admin.parties.some((p) => p.contact !== null)).toBe(true);
    expect(admin.documents.every((d) => !d.restricted)).toBe(true);
  });

  it('refuse la synthèse financière sans droit financier (403) et la masque dans la liste', async () => {
    const { app } = await buildLocalApp({
      mutate: (data) => ({
        ...data,
        memberships: data.memberships.map((m) =>
          m.userId === MANAGER_HT_CE
            ? { ...m, permissions: m.permissions.filter((p) => p !== 'acquisition.finance.read') }
            : m,
        ),
      }),
    });
    expect(
      (await call(app, `${base}/${ACQ_PARTIAL}/financial-summary`, { userId: MANAGER_HT_CE })).status,
    ).toBe(403);
    const list = body<ListBody>(await call(app, base, { userId: MANAGER_HT_CE }));
    expect(list.items.every((i) => i.sellerPayment === null)).toBe(true);
  });

  it('filtre par ferme, absence de ferme, état, responsable et échéance', async () => {
    const { app } = await buildLocalApp();
    const list = async (query: Record<string, string>) =>
      ids(body<ListBody>(await call(app, base, { userId: ADMIN_A, query })));
    expect(await list({ destination: FARM_HT })).toEqual([ACQ_PARTIAL]);
    expect(await list({ destination: 'none' })).toEqual([ACQ_CENTRAL]);
    expect(await list({ status: 'procedures' })).toEqual([ACQ_PAID]);
    expect(await list({ responsibleUserId: MANAGER_HT_CE })).toEqual([ACQ_PAID]);
    expect(await list({ dueBefore: '2026-10-01' })).toEqual([ACQ_PAID]);
    expect((await call(app, base, { userId: ADMIN_A, query: { destination: 'ailleurs' } })).status).toBe(400);
  });
});

describe('acquisitions foncières — avancement et paiements indépendants', () => {
  it('un terrain payé intégralement garde ses démarches ouvertes et n’est pas clôturé', async () => {
    const { app } = await buildLocalApp();
    const detail = body<{
      status: string;
      closure: unknown;
      operationalAvailability: string;
      steps: Array<{ type: string; status: string; blockedReason: string | null }>;
      followUps: Array<{ stepId: string | null }>;
    }>(await call(app, `${base}/${ACQ_PAID}`, { userId: ADMIN_A }));
    const summary = body<Summary>(
      await call(app, `${base}/${ACQ_PAID}/financial-summary`, { userId: ADMIN_A }),
    );
    expect(summary.seller).toMatchObject({ status: 'paid', remainingMinor: 0 });
    expect(detail.status).toBe('procedures');
    expect(detail.closure).toBeNull();
    expect(detail.operationalAvailability).toBe('available');
    const boundary = detail.steps.find((s) => s.type === 'boundary_marking');
    expect(boundary?.status).toBe('blocked');
    expect(boundary?.blockedReason).toMatch(/médiation/);
    expect(detail.steps.find((s) => s.type === 'title')?.status).toBe('todo');
  });

  it('prix 1 000, paiements 300 + 200, frais 80 : 500 restants au vendeur, 580 payés', async () => {
    const { app } = await buildLocalApp();
    const summary = body<Summary>(
      await call(app, `${base}/${ACQ_PARTIAL}/financial-summary`, { userId: ADMIN_A }),
    );
    expect(summary.agreedPriceMinor).toBe(1_000_000);
    expect(summary.seller).toMatchObject({
      paidNetMinor: 500_000,
      remainingMinor: 500_000,
      status: 'partial',
    });
    expect(summary.fees).toMatchObject({ validatedMinor: 80_000, paidNetMinor: 80_000 });
    expect(summary.totalPaidNetMinor).toBe(580_000);
    expect(summary.totalCommittedMinor).toBe(1_080_000);
  });

  it('une avance familiale remboursée n’augmente qu’une fois le coût du dossier', async () => {
    const { app } = await buildLocalApp();
    const summary = body<Summary>(
      await call(app, `${base}/${ACQ_PARTIAL}/financial-summary`, { userId: ADMIN_A }),
    );
    expect(summary.memberAdvances).toEqual({
      advancedMinor: 80_000,
      reimbursedMinor: 80_000,
      outstandingMinor: 0,
    });
    expect(summary.fees.paidNetMinor).toBe(80_000);
  });

  it('un prix révisé est versionné et les brouillons ne sont pas des engagements', async () => {
    const { app } = await buildLocalApp();
    const summary = body<Summary>(
      await call(app, `${base}/${ACQ_PAID}/financial-summary`, { userId: ADMIN_A }),
    );
    expect(summary).toMatchObject({ agreedPriceMinor: 600_000, agreementVersion: 2 });
    expect(summary.priceHistory).toHaveLength(2);
    expect(summary.fees).toMatchObject({ validatedMinor: 45_000, draftMinor: 30_000 });
    expect(summary.totalCommittedMinor).toBe(645_000);
  });

  it('un dossier bloqué sans ferme expose son blocage et son avancement sans prix convenu', async () => {
    const { app } = await buildLocalApp();
    const list = body<ListBody>(await call(app, base, { userId: ADMIN_A }));
    const central = list.items.find((i) => i.id === ACQ_CENTRAL);
    expect(central).toMatchObject({ destinationFarm: null, sellerPayment: { status: 'no_agreement' } });
    expect(central?.progress).toMatchObject({ blockedSteps: 1, overdueSteps: 1, percentDone: 14 });
  });
});

describe('synthèse financière — cas limites', () => {
  const doc = (
    id: string,
    nature: BusinessDocument['nature'],
    amountMinor: number,
    status: BusinessDocument['status'] = 'validated',
  ): BusinessDocument => ({
    id,
    organizationId: ORG_A,
    kind: 'expense',
    nature,
    category: nature === 'land_purchase' ? 'seller_price' : 'notary',
    label: id,
    amountMinor,
    status,
    date: '2026-01-01',
    acquisitionId: ACQ_PARTIAL,
    acquisitionStepId: null,
    agreementId: null,
    counterpartyPartyId: null,
  });
  const settlement = (
    id: string,
    documentId: string,
    amountMinor: number,
    kind: Settlement['kind'] = 'payment',
  ): Settlement => ({
    id,
    organizationId: ORG_A,
    documentId,
    kind,
    amountMinor,
    date: '2026-01-02',
    paidBy: { kind: 'cash_account', cashAccountId: ADMIN_A, userId: null },
  });
  const agreement = (version: number, agreedPriceMinor: number, superseded: boolean) => ({
    id: `a${version}`,
    acquisitionId: ACQ_PARTIAL,
    version,
    agreedPriceMinor,
    agreedOn: '2026-01-01',
    supersededAt: superseded ? '2026-02-01T00:00:00.000Z' : null,
    note: '',
  });

  it('un prix révisé sous les montants payés révèle un trop-perçu explicite', () => {
    const summary = summarizeAcquisitionFinances({
      agreements: [agreement(1, 1000, true), agreement(2, 400, false)],
      documents: [doc('prix', 'land_purchase', 400)],
      settlements: [settlement('s1', 'prix', 500)],
      reimbursements: [],
      budgets: [],
    });
    expect(summary.seller).toEqual({
      paidNetMinor: 500,
      remainingMinor: 0,
      overpaidMinor: 100,
      status: 'overpaid',
    });
  });

  it('un dossier abandonné conserve coûts payés et remboursements reçus', () => {
    const summary = summarizeAcquisitionFinances({
      agreements: [agreement(1, 1000, false)],
      documents: [
        doc('prix', 'land_purchase', 1000),
        doc('frais', 'acquisition_fee', 50),
        doc('annule', 'acquisition_fee', 70, 'cancelled'),
      ],
      settlements: [
        settlement('s1', 'prix', 300),
        settlement('r1', 'prix', 300, 'refund_received'),
        settlement('s2', 'frais', 50),
      ],
      reimbursements: [],
      budgets: [],
    });
    expect(summary.seller.paidNetMinor).toBe(0);
    expect(summary.refundsReceivedMinor).toBe(300);
    expect(summary.fees.validatedMinor).toBe(50);
    expect(summary.totalPaidNetMinor).toBe(50);
    expect(summary.sourceDocumentIds).toContain('annule');
  });
});
