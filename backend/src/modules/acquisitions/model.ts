import { z } from 'zod';
import { HectaresSchema, LocalDateSchema, TimestampSchema, UuidSchema } from '../../shared/schemas.js';

/**
 * Suivi des faits et pièces d'une acquisition foncière. Le modèle d'étapes reprend
 * le processus décrit par la famille ; il ne certifie aucune procédure légale.
 */
export const AcquisitionStatusSchema = z.enum([
  'prospection',
  'study',
  'acquisition',
  'procedures',
  'closed',
  'suspended',
  'abandoned',
]);

export const StepTypeSchema = z.enum([
  'visit',
  'document_check',
  'seller_agreement',
  'seller_payment',
  'notary',
  'surveyor',
  'boundary_marking',
  'registration',
  'title',
  'other',
]);

export const StepStatusSchema = z.enum([
  'todo',
  'in_progress',
  'waiting_third_party',
  'blocked',
  'done',
  'not_applicable',
]);
export type StepStatus = z.infer<typeof StepStatusSchema>;

export const LandAcquisitionSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  reference: z.string().min(1),
  name: z.string().min(1),
  region: z.string().min(1),
  commune: z.string().min(1),
  announcedSurfaceHa: HectaresSchema.nullable(),
  announcedSurfaceSource: z.string().nullable(),
  measuredSurfaceHa: HectaresSchema.nullable(),
  measuredSurfaceSource: z.string().nullable(),
  /** Ferme de destination, éventuellement encore à définir. */
  destinationFarmId: UuidSchema.nullable(),
  /** `organization` : visible avec `acquisition.central` ; `farm` : avec l'accès à la ferme de destination. */
  accessScope: z.enum(['organization', 'farm']),
  /** Fiche terrain liée, sans que la propriété soit réputée acquise. */
  landId: UuidSchema.nullable(),
  responsibleUserId: UuidSchema,
  status: AcquisitionStatusSchema,
  /** Disponibilité pour l'exploitation, déclarée par un responsable : indépendante du paiement et du titre. */
  operationalAvailability: z.strictObject({
    status: z.enum(['not_declared', 'available', 'unavailable']),
    declaredBy: UuidSchema.nullable(),
    declaredAt: TimestampSchema.nullable(),
  }),
  templateId: UuidSchema,
  templateVersion: z.number().int().min(1),
  closure: z
    .strictObject({
      closedAt: TimestampSchema,
      closedBy: UuidSchema,
      reason: z.string().min(1),
      references: z.array(z.string()),
    })
    .nullable(),
  createdAt: TimestampSchema,
  updatedAt: TimestampSchema,
  version: z.number().int().min(1),
  isFictitious: z.boolean(),
});
export type LandAcquisition = z.infer<typeof LandAcquisitionSchema>;

export const StepTemplateSchema = z.strictObject({
  id: UuidSchema,
  organizationId: UuidSchema,
  version: z.number().int().min(1),
  name: z.string().min(1),
  steps: z.array(z.strictObject({ type: StepTypeSchema, label: z.string().min(1) })),
});

export const AcquisitionStepSchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  type: StepTypeSchema,
  label: z.string().min(1),
  order: z.number().int().min(1),
  status: StepStatusSchema,
  responsibleUserId: UuidSchema,
  dueDate: LocalDateSchema.nullable(),
  plannedDate: LocalDateSchema.nullable(),
  actualDate: LocalDateSchema.nullable(),
  blockedReason: z.string().nullable(),
  references: z.array(z.strictObject({ kind: z.string().min(1), value: z.string().min(1) })),
});
export type AcquisitionStep = z.infer<typeof AcquisitionStepSchema>;

export const AcquisitionPartySchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  role: z.enum(['seller', 'notary', 'surveyor', 'other']),
  displayName: z.string().min(1),
  /** Coordonnées protégées : `acquisition.documents.read` requis. */
  contact: z.string().nullable(),
});
export type AcquisitionParty = z.infer<typeof AcquisitionPartySchema>;

export const AcquisitionAgreementSchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  version: z.number().int().min(1),
  agreedPriceMinor: z.number().int().min(0),
  agreedOn: LocalDateSchema,
  supersededAt: TimestampSchema.nullable(),
  note: z.string(),
});
export type AcquisitionAgreement = z.infer<typeof AcquisitionAgreementSchema>;

export const AcquisitionFollowUpSchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  stepId: UuidSchema.nullable(),
  date: LocalDateSchema,
  action: z.string().min(1),
  contactPartyId: UuidSchema.nullable(),
  nextFollowUpDate: LocalDateSchema.nullable(),
  authorUserId: UuidSchema,
});
export type AcquisitionFollowUp = z.infer<typeof AcquisitionFollowUpSchema>;

export const AcquisitionDocumentSchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  stepId: UuidSchema.nullable(),
  title: z.string().min(1),
  role: z.enum(['contract', 'receipt', 'plan', 'identity', 'note', 'other']),
  /** `sensitive` : contrats, plans, récépissés ; `acquisition.documents.read` requis. */
  accessLevel: z.enum(['standard', 'sensitive']),
  /** Aucun fichier réel dans les données fictives. */
  fileRef: z.string().nullable(),
});
export type AcquisitionDocument = z.infer<typeof AcquisitionDocumentSchema>;

export const FeeCategorySchema = z.enum([
  'seller_price',
  'notary',
  'surveyor',
  'boundary',
  'registration',
  'title',
  'travel',
  'other',
]);
export type FeeCategory = z.infer<typeof FeeCategorySchema>;

export const AcquisitionBudgetSchema = z.strictObject({
  id: UuidSchema,
  acquisitionId: UuidSchema,
  category: FeeCategorySchema,
  /** Budget indicatif, distinct d'un engagement validé. */
  budgetMinor: z.number().int().min(0),
});
export type AcquisitionBudget = z.infer<typeof AcquisitionBudgetSchema>;

export interface AcquisitionsRepository {
  listAcquisitions(organizationId: string): Promise<LandAcquisition[]>;
  listSteps(acquisitionId: string): Promise<AcquisitionStep[]>;
  listFollowUps(acquisitionId: string): Promise<AcquisitionFollowUp[]>;
  listParties(acquisitionId: string): Promise<AcquisitionParty[]>;
  listAgreements(acquisitionId: string): Promise<AcquisitionAgreement[]>;
  listDocuments(acquisitionId: string): Promise<AcquisitionDocument[]>;
  listBudgets(acquisitionId: string): Promise<AcquisitionBudget[]>;
}
