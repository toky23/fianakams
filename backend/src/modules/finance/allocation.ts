import { errors } from '../../shared/errors.js';

/**
 * Règles de ventilation et de consolidation par ferme (étape 2 à venir pour la
 * persistance et les routes). Montants en unités mineures entières.
 */
export type FinancialDocumentKind = 'expense' | 'sale' | 'family_contribution' | 'transfer';

export interface AllocationLine {
  /** `null` : portée entreprise (frais centraux non ventilés). */
  readonly farmId: string | null;
  readonly amountMinor: number;
}

export interface FinancialDocument {
  readonly id: string;
  readonly kind: FinancialDocumentKind;
  readonly amountMinor: number;
  readonly allocations: readonly AllocationLine[];
}

export function validateAllocations(document: FinancialDocument): void {
  const problems: string[] = [];
  if (!Number.isSafeInteger(document.amountMinor) || document.amountMinor <= 0) {
    problems.push('Le montant doit être un entier strictement positif en unités mineures.');
  }
  const seen = new Set<string | null>();
  let total = 0;
  for (const line of document.allocations) {
    if (!Number.isSafeInteger(line.amountMinor) || line.amountMinor <= 0) {
      problems.push('Chaque ventilation doit être un entier strictement positif.');
    }
    if (seen.has(line.farmId)) problems.push('Une même destination ne peut être ventilée deux fois.');
    seen.add(line.farmId);
    total += line.amountMinor;
  }
  if (document.allocations.length === 0) problems.push('Au moins une ventilation est requise.');
  if (total !== document.amountMinor)
    problems.push('La somme des ventilations doit égaler le montant du document.');
  if (problems.length > 0)
    throw errors.businessRule('Ventilation invalide.', { allocations: [...new Set(problems)] });
}

export interface ConsolidationScope {
  readonly farmIds: ReadonlySet<string>;
  /** Inclut les lignes de portée entreprise (droit `finance.organization`). */
  readonly includeOrganization: boolean;
}

export interface ConsolidatedTotals {
  readonly salesMinor: number;
  readonly expensesMinor: number;
  /** Financements familiaux : jamais comptés comme recettes d'exploitation. */
  readonly familyContributionsMinor: number;
  readonly byFarm: Readonly<Record<string, { salesMinor: number; expensesMinor: number }>>;
  readonly organizationExpensesMinor: number;
  /** Transferts internes exclus du chiffre d'affaires et des charges consolidés. */
  readonly excludedTransferCount: number;
}

/** Chaque ligne de ventilation est comptée une seule fois, dans le seul périmètre autorisé. */
export function consolidate(
  documents: readonly FinancialDocument[],
  scope: ConsolidationScope,
): ConsolidatedTotals {
  let salesMinor = 0;
  let expensesMinor = 0;
  let familyContributionsMinor = 0;
  let organizationExpensesMinor = 0;
  let excludedTransferCount = 0;
  const byFarm: Record<string, { salesMinor: number; expensesMinor: number }> = {};
  for (const farmId of scope.farmIds) byFarm[farmId] = { salesMinor: 0, expensesMinor: 0 };

  for (const document of documents) {
    validateAllocations(document);
    if (document.kind === 'transfer') {
      excludedTransferCount += 1;
      continue;
    }
    for (const line of document.allocations) {
      const inScope = line.farmId === null ? scope.includeOrganization : scope.farmIds.has(line.farmId);
      if (!inScope) continue;
      if (document.kind === 'family_contribution') {
        familyContributionsMinor += line.amountMinor;
        continue;
      }
      const farm = line.farmId === null ? null : byFarm[line.farmId];
      if (document.kind === 'sale') {
        salesMinor += line.amountMinor;
        if (farm) farm.salesMinor += line.amountMinor;
      } else {
        expensesMinor += line.amountMinor;
        if (farm) farm.expensesMinor += line.amountMinor;
        else organizationExpensesMinor += line.amountMinor;
      }
    }
  }
  return {
    salesMinor,
    expensesMinor,
    familyContributionsMinor,
    byFarm,
    organizationExpensesMinor,
    excludedTransferCount,
  };
}
