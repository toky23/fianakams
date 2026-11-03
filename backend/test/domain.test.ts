import { describe, expect, it } from 'vitest';
import type { Land } from '../src/modules/farms/model.js';
import { assertPlotFitsLand, summarizeLandSurface } from '../src/modules/farms/surface.js';
import {
  consolidate,
  validateAllocations,
  type FinancialDocument,
} from '../src/modules/finance/allocation.js';
import { AppError } from '../src/shared/errors.js';
import { formatDecimal, parseDecimal, sumDecimals } from '../src/shared/decimal.js';
import { HectaresSchema } from '../src/shared/schemas.js';
import { FARM_CE, FARM_HT, FARM_SO } from './helpers.js';

const land: Land = {
  id: '00000000-0000-4000-8000-00000000a001',
  organizationId: '00000000-0000-4000-8000-000000000001',
  farmId: FARM_HT,
  name: 'Terrain',
  surfaceHa: '12.5',
  uses: ['crops'],
  location: null,
  status: 'active',
};

describe('surfaces décimales', () => {
  it('additionne sans erreur d’arrondi', () => {
    expect(formatDecimal(sumDecimals(['0.1', '0.2']))).toBe('0.3');
    expect(formatDecimal(sumDecimals(['4.25', '6', '2.25']))).toBe('12.5');
    expect(formatDecimal(parseDecimal('0.0001'))).toBe('0.0001');
    expect(() => parseDecimal('1.00001')).toThrow(RangeError);
  });

  it('un terrain de 12,5 ha accepte des parcelles jusqu’à sa surface et refuse un dépassement', () => {
    expect(summarizeLandSurface(land, ['4.25', '6'])).toEqual({
      plotsSurfaceHa: '10.25',
      remainingSurfaceHa: '2.25',
    });
    expect(() => assertPlotFitsLand(land, ['4.25', '6'], '2.25')).not.toThrow();
    try {
      assertPlotFitsLand(land, ['4.25', '6'], '2.2501');
      expect.unreachable();
    } catch (error) {
      expect(error).toBeInstanceOf(AppError);
      expect((error as AppError).code).toBe('BUSINESS_RULE_VIOLATION');
    }
  });

  it.each(['0', '-1', '1.23456', '100000.0001', 'abc', '1,5'])('refuse la surface %s', (value) => {
    expect(HectaresSchema.safeParse(value).success).toBe(false);
  });
});

describe('ventilation et consolidation financières', () => {
  const sharedExpense: FinancialDocument = {
    id: 'charge-partagee',
    kind: 'expense',
    amountMinor: 100,
    allocations: [
      { farmId: FARM_HT, amountMinor: 60 },
      { farmId: FARM_CE, amountMinor: 40 },
    ],
  };

  it('une charge de 100 ventilée 60/40 reste égale à 100 au niveau familial', () => {
    const totals = consolidate([sharedExpense], {
      farmIds: new Set([FARM_HT, FARM_CE]),
      includeOrganization: true,
    });
    expect(totals.expensesMinor).toBe(100);
    expect(totals.byFarm[FARM_HT]).toEqual({ salesMinor: 0, expensesMinor: 60 });
    expect(totals.byFarm[FARM_CE]).toEqual({ salesMinor: 0, expensesMinor: 40 });
  });

  it('ne consolide que les fermes autorisées', () => {
    const totals = consolidate([sharedExpense], { farmIds: new Set([FARM_HT]), includeOrganization: false });
    expect(totals.expensesMinor).toBe(60);
    expect(totals.byFarm[FARM_CE]).toBeUndefined();
  });

  it('exclut les transferts internes et ne compte pas les apports comme recettes', () => {
    const documents: FinancialDocument[] = [
      { id: 'vente', kind: 'sale', amountMinor: 500, allocations: [{ farmId: FARM_SO, amountMinor: 500 }] },
      {
        id: 'transfert',
        kind: 'transfer',
        amountMinor: 200,
        allocations: [{ farmId: FARM_HT, amountMinor: 200 }],
      },
      {
        id: 'apport',
        kind: 'family_contribution',
        amountMinor: 300,
        allocations: [{ farmId: null, amountMinor: 300 }],
      },
      { id: 'frais', kind: 'expense', amountMinor: 50, allocations: [{ farmId: null, amountMinor: 50 }] },
    ];
    const totals = consolidate(documents, {
      farmIds: new Set([FARM_HT, FARM_SO]),
      includeOrganization: true,
    });
    expect(totals).toMatchObject({
      salesMinor: 500,
      expensesMinor: 50,
      familyContributionsMinor: 300,
      organizationExpensesMinor: 50,
      excludedTransferCount: 1,
    });
    const withoutCentral = consolidate(documents, {
      farmIds: new Set([FARM_HT, FARM_SO]),
      includeOrganization: false,
    });
    expect(withoutCentral.familyContributionsMinor).toBe(0);
    expect(withoutCentral.expensesMinor).toBe(0);
  });

  it.each([
    [[{ farmId: FARM_HT, amountMinor: 60 }], 'somme'],
    [
      [
        { farmId: FARM_HT, amountMinor: 50 },
        { farmId: FARM_HT, amountMinor: 50 },
      ],
      'deux fois',
    ],
    [[{ farmId: FARM_HT, amountMinor: 100.5 }], 'entier'],
  ])('refuse une ventilation incohérente (%o)', (allocations, reason) => {
    expect(() => validateAllocations({ id: 'x', kind: 'expense', amountMinor: 100, allocations })).toThrow(
      AppError,
    );
    try {
      validateAllocations({ id: 'x', kind: 'expense', amountMinor: 100, allocations });
    } catch (error) {
      expect(JSON.stringify((error as AppError).fieldErrors)).toContain(reason);
    }
  });
});
