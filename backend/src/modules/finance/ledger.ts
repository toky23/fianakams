import { z } from 'zod';
import { LocalDateSchema, UuidSchema } from '../../shared/schemas.js';
import { FeeCategorySchema } from '../acquisitions/model.js';

/**
 * Sous-ensemble en lecture des futurs `BusinessDocument` et `Settlement`
 * (étape 2). Les acquisitions s'y réfèrent : aucune table de paiement parallèle.
 */
export const BusinessDocumentSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  kind: z.enum(['expense']),
  nature: z.enum(['land_purchase', 'acquisition_fee']),
  category: FeeCategorySchema,
  label: z.string().min(1),
  amountMinor: z.number().int().min(0),
  /** Seuls les documents validés constituent un engagement. */
  status: z.enum(['draft', 'validated', 'cancelled']),
  date: LocalDateSchema,
  acquisitionId: UuidSchema,
  acquisitionStepId: UuidSchema.nullable(),
  agreementId: UuidSchema.nullable(),
  counterpartyPartyId: UuidSchema.nullable(),
});
export type BusinessDocument = z.infer<typeof BusinessDocumentSchema>;

export const SettlementSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  documentId: UuidSchema,
  /** `refund_received` : remboursement reçu, jamais une recette de vente agricole. */
  kind: z.enum(['payment', 'refund_received']),
  amountMinor: z.number().int().min(1),
  date: LocalDateSchema,
  paidBy: z.strictObject({
    kind: z.enum(['cash_account', 'member_advance']),
    cashAccountId: UuidSchema.nullable(),
    userId: UuidSchema.nullable(),
  }),
});
export type Settlement = z.infer<typeof SettlementSchema>;

/** Remboursement d'une avance personnelle : mouvement de trésorerie, pas un nouveau coût. */
export const AdvanceReimbursementSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  settlementId: UuidSchema,
  userId: UuidSchema,
  amountMinor: z.number().int().min(1),
  date: LocalDateSchema,
  fromCashAccountId: UuidSchema,
});
export type AdvanceReimbursement = z.infer<typeof AdvanceReimbursementSchema>;

export interface FinanceLedgerRepository {
  listDocumentsForAcquisition(organizationId: string, acquisitionId: string): Promise<BusinessDocument[]>;
  listSettlements(organizationId: string, documentIds: readonly string[]): Promise<Settlement[]>;
  listAdvanceReimbursements(
    organizationId: string,
    settlementIds: readonly string[],
  ): Promise<AdvanceReimbursement[]>;
}
