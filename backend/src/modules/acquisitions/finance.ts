import type { AdvanceReimbursement, BusinessDocument, Settlement } from '../finance/ledger.js';
import type { AcquisitionAgreement, AcquisitionBudget, FeeCategory } from './model.js';

export interface CategoryLine {
  readonly category: FeeCategory;
  readonly budgetMinor: number | null;
  readonly validatedMinor: number;
  readonly paidMinor: number;
}

export interface AcquisitionFinancialSummary {
  /** Prix contractuel courant (dernière version non remplacée), `null` sans accord. */
  readonly agreedPriceMinor: number | null;
  readonly agreementVersion: number | null;
  readonly priceHistory: ReadonlyArray<{
    version: number;
    agreedPriceMinor: number;
    supersededAt: string | null;
  }>;
  /** Règlement du vendeur, affiché séparément des frais de démarches. */
  readonly seller: {
    readonly paidNetMinor: number;
    readonly remainingMinor: number;
    /** Payé au-delà du prix courant : situation d'avoir ou de remboursement à traiter explicitement. */
    readonly overpaidMinor: number;
    readonly status: 'no_agreement' | 'unpaid' | 'partial' | 'paid' | 'overpaid';
  };
  readonly fees: {
    readonly validatedMinor: number;
    readonly paidNetMinor: number;
    readonly remainingMinor: number;
    /** Estimations non validées : ni engagement ni coût. */
    readonly draftMinor: number;
    readonly byCategory: readonly CategoryLine[];
  };
  readonly budgetMinor: number;
  readonly totalCommittedMinor: number;
  readonly totalPaidNetMinor: number;
  readonly refundsReceivedMinor: number;
  readonly memberAdvances: {
    readonly advancedMinor: number;
    readonly reimbursedMinor: number;
    readonly outstandingMinor: number;
  };
  readonly sourceDocumentIds: readonly string[];
  readonly warnings: readonly string[];
}

/**
 * Calcule la synthèse depuis les documents et règlements financiers existants :
 * le prix est compté une fois (ses acomptes sont des règlements du même document),
 * une avance remboursée ne crée pas de second coût, les brouillons et annulations
 * n'entrent pas dans les engagements.
 */
export function summarizeAcquisitionFinances(input: {
  readonly agreements: readonly AcquisitionAgreement[];
  readonly documents: readonly BusinessDocument[];
  readonly settlements: readonly Settlement[];
  readonly reimbursements: readonly AdvanceReimbursement[];
  readonly budgets: readonly AcquisitionBudget[];
}): AcquisitionFinancialSummary {
  const warnings: string[] = [];
  const sorted = [...input.agreements].sort((a, b) => a.version - b.version);
  const current = sorted.filter((a) => a.supersededAt === null).at(-1) ?? null;

  const validated = input.documents.filter((d) => d.status === 'validated');
  const net = (documentIds: ReadonlySet<string>) =>
    input.settlements
      .filter((s) => documentIds.has(s.documentId))
      .reduce((sum, s) => sum + (s.kind === 'payment' ? s.amountMinor : -s.amountMinor), 0);

  const purchaseDocs = validated.filter((d) => d.nature === 'land_purchase');
  if (purchaseDocs.length > 1)
    warnings.push('Plusieurs documents de prix d’achat validés : vérifier le doublon.');
  if (current && purchaseDocs.some((d) => d.amountMinor !== current.agreedPriceMinor)) {
    warnings.push('Le document de prix ne correspond pas au prix convenu courant.');
  }
  const sellerPaid = net(new Set(purchaseDocs.map((d) => d.id)));
  const price = current?.agreedPriceMinor ?? null;
  const overpaid = price === null ? 0 : Math.max(0, sellerPaid - price);
  const sellerRemaining = price === null ? 0 : Math.max(0, price - sellerPaid);
  const sellerStatus =
    price === null
      ? 'no_agreement'
      : overpaid > 0
        ? 'overpaid'
        : sellerPaid === 0
          ? 'unpaid'
          : sellerRemaining === 0
            ? 'paid'
            : 'partial';

  const feeDocs = validated.filter((d) => d.nature === 'acquisition_fee');
  const feesValidated = feeDocs.reduce((sum, d) => sum + d.amountMinor, 0);
  const feesPaid = net(new Set(feeDocs.map((d) => d.id)));
  const draftMinor = input.documents
    .filter((d) => d.status === 'draft' && d.nature === 'acquisition_fee')
    .reduce((sum, d) => sum + d.amountMinor, 0);

  const categories = new Set<FeeCategory>([
    ...input.budgets.map((b) => b.category),
    ...feeDocs.map((d) => d.category),
  ]);
  const byCategory: CategoryLine[] = [...categories].sort().map((category) => {
    const docs = feeDocs.filter((d) => d.category === category);
    const budgets = input.budgets.filter((b) => b.category === category);
    return {
      category,
      budgetMinor: budgets.length ? budgets.reduce((s, b) => s + b.budgetMinor, 0) : null,
      validatedMinor: docs.reduce((s, d) => s + d.amountMinor, 0),
      paidMinor: net(new Set(docs.map((d) => d.id))),
    };
  });

  const validIds = new Set(validated.map((d) => d.id));
  const advances = input.settlements.filter(
    (s) => validIds.has(s.documentId) && s.kind === 'payment' && s.paidBy.kind === 'member_advance',
  );
  const advanceIds = new Set(advances.map((s) => s.id));
  const advancedMinor = advances.reduce((sum, s) => sum + s.amountMinor, 0);
  const reimbursedMinor = input.reimbursements
    .filter((r) => advanceIds.has(r.settlementId))
    .reduce((sum, r) => sum + r.amountMinor, 0);
  if (reimbursedMinor > advancedMinor) warnings.push('Remboursements d’avances supérieurs aux avances.');

  return {
    agreedPriceMinor: price,
    agreementVersion: current?.version ?? null,
    priceHistory: sorted.map((a) => ({
      version: a.version,
      agreedPriceMinor: a.agreedPriceMinor,
      supersededAt: a.supersededAt,
    })),
    seller: {
      paidNetMinor: sellerPaid,
      remainingMinor: sellerRemaining,
      overpaidMinor: overpaid,
      status: sellerStatus,
    },
    fees: {
      validatedMinor: feesValidated,
      paidNetMinor: feesPaid,
      remainingMinor: Math.max(0, feesValidated - feesPaid),
      draftMinor,
      byCategory,
    },
    budgetMinor: input.budgets.reduce((sum, b) => sum + b.budgetMinor, 0),
    totalCommittedMinor: (price ?? 0) + feesValidated,
    totalPaidNetMinor: sellerPaid + feesPaid,
    refundsReceivedMinor: input.settlements
      .filter((s) => validIds.has(s.documentId) && s.kind === 'refund_received')
      .reduce((sum, s) => sum + s.amountMinor, 0),
    memberAdvances: {
      advancedMinor,
      reimbursedMinor,
      outstandingMinor: Math.max(0, advancedMinor - reimbursedMinor),
    },
    sourceDocumentIds: input.documents.map((d) => d.id),
    warnings,
  };
}
