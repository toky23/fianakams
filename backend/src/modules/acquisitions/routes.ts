import { z } from 'zod';
import { errors } from '../../shared/errors.js';
import { type Identity, jsonResponse } from '../../shared/http.js';
import { paginate, parsePageQuery } from '../../shared/pagination.js';
import type { Route } from '../../shared/router.js';
import { LocalDateSchema, OrganizationIdParamsSchema, UuidSchema } from '../../shared/schemas.js';
import { localDateIn } from '../../shared/time.js';
import { parseOrThrow } from '../../shared/validation.js';
import { resolveAccessibleFarms } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { FinanceLedgerRepository } from '../finance/ledger.js';
import { requireMembership } from '../organization/access.js';
import type { OrganizationRepository } from '../organization/model.js';
import { acquisitionRights, canSeeAcquisition, summarizeProgress } from './access.js';
import { summarizeAcquisitionFinances } from './finance.js';
import { AcquisitionStatusSchema, type AcquisitionsRepository, type LandAcquisition } from './model.js';

export interface AcquisitionRouteDeps {
  readonly organizations: OrganizationRepository;
  readonly farms: FarmsRepository;
  readonly acquisitions: AcquisitionsRepository;
  readonly ledger: FinanceLedgerRepository;
  readonly now: () => Date;
}

const ListQuerySchema = z.object({
  destination: z.union([UuidSchema, z.literal('none')]).optional(),
  status: AcquisitionStatusSchema.optional(),
  responsibleUserId: UuidSchema.optional(),
  dueBefore: LocalDateSchema.optional(),
});

const DetailParamsSchema = z.object({ organizationId: UuidSchema, acquisitionId: UuidSchema });

export function acquisitionRoutes(deps: AcquisitionRouteDeps): Route[] {
  const { organizations, farms, acquisitions, ledger } = deps;

  async function visibleAcquisitions(identity: Identity, organizationId: string) {
    const membership = await requireMembership(organizations, identity, organizationId);
    const rights = acquisitionRights(membership);
    const accessible = await resolveAccessibleFarms(farms, membership);
    const farmNames = new Map(accessible.map((a) => [a.farm.id, a.farm.name]));
    const items = (await acquisitions.listAcquisitions(organizationId)).filter((a) =>
      canSeeAcquisition(rights, new Set(farmNames.keys()), a),
    );
    const organization = await organizations.getOrganization(organizationId);
    const today = localDateIn(organization?.timezone ?? 'UTC', deps.now());
    return { membership, rights, farmNames, items, today };
  }

  async function finances(organizationId: string, acquisition: LandAcquisition) {
    const [documents, agreements, budgets] = await Promise.all([
      ledger.listDocumentsForAcquisition(organizationId, acquisition.id),
      acquisitions.listAgreements(acquisition.id),
      acquisitions.listBudgets(acquisition.id),
    ]);
    const settlements = await ledger.listSettlements(
      organizationId,
      documents.map((d) => d.id),
    );
    const reimbursements = await ledger.listAdvanceReimbursements(
      organizationId,
      settlements.map((s) => s.id),
    );
    return summarizeAcquisitionFinances({ agreements, documents, settlements, reimbursements, budgets });
  }

  async function requireAcquisition(identity: Identity, params: Record<string, string>) {
    const { organizationId, acquisitionId } = parseOrThrow(DetailParamsSchema, params);
    const context = await visibleAcquisitions(identity, organizationId);
    const acquisition = context.items.find((a) => a.id === acquisitionId);
    if (!acquisition) throw errors.notFound();
    return { ...context, organizationId, acquisition };
  }

  const summaryOf = (a: LandAcquisition, farmNames: Map<string, string>) => ({
    id: a.id,
    reference: a.reference,
    name: a.name,
    region: a.region,
    commune: a.commune,
    destinationFarm: a.destinationFarmId
      ? { id: a.destinationFarmId, name: farmNames.get(a.destinationFarmId) ?? null }
      : null,
    accessScope: a.accessScope,
    landId: a.landId,
    status: a.status,
    responsibleUserId: a.responsibleUserId,
    operationalAvailability: a.operationalAvailability.status,
    announcedSurfaceHa: a.announcedSurfaceHa,
    measuredSurfaceHa: a.measuredSurfaceHa,
    isFictitious: a.isFictitious,
  });

  return [
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/land-acquisitions',
      auth: true,
      async handler({ identity, params, request }) {
        const { organizationId } = parseOrThrow(OrganizationIdParamsSchema, params);
        const query = parseOrThrow(ListQuerySchema, request.query);
        const page = parsePageQuery(request.query);
        const { rights, farmNames, items, today } = await visibleAcquisitions(identity, organizationId);
        const rows = await Promise.all(
          items
            .filter((a) => !query.status || a.status === query.status)
            .filter((a) => !query.responsibleUserId || a.responsibleUserId === query.responsibleUserId)
            .filter((a) =>
              query.destination === undefined
                ? true
                : query.destination === 'none'
                  ? a.destinationFarmId === null
                  : a.destinationFarmId === query.destination,
            )
            .map(async (a) => {
              const progress = summarizeProgress(await acquisitions.listSteps(a.id), today);
              const seller = rights.financeRead ? (await finances(organizationId, a)).seller : null;
              return { ...summaryOf(a, farmNames), progress, sellerPayment: seller };
            }),
        );
        const filtered = rows
          .filter(
            (r) =>
              !query.dueBefore ||
              (r.progress.nextDueDate !== null && r.progress.nextDueDate <= query.dueBefore),
          )
          .sort((a, b) => a.reference.localeCompare(b.reference));
        return jsonResponse(200, paginate(filtered, page), request.requestId);
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/land-acquisitions/{acquisitionId}',
      auth: true,
      async handler({ identity, params, request }) {
        const { acquisition, rights, farmNames, today } = await requireAcquisition(identity, params);
        const [steps, followUps, parties, documents] = await Promise.all([
          acquisitions.listSteps(acquisition.id),
          acquisitions.listFollowUps(acquisition.id),
          acquisitions.listParties(acquisition.id),
          acquisitions.listDocuments(acquisition.id),
        ]);
        return jsonResponse(
          200,
          {
            ...summaryOf(acquisition, farmNames),
            announcedSurfaceSource: acquisition.announcedSurfaceSource,
            measuredSurfaceSource: acquisition.measuredSurfaceSource,
            availabilityDeclaration: acquisition.operationalAvailability,
            closure: acquisition.closure,
            templateVersion: acquisition.templateVersion,
            version: acquisition.version,
            progress: summarizeProgress(steps, today),
            steps: [...steps].sort((a, b) => a.order - b.order),
            followUps: [...followUps].sort((a, b) => b.date.localeCompare(a.date)),
            parties: parties.map((p) => ({
              id: p.id,
              role: p.role,
              displayName: p.displayName,
              contact: rights.documentsRead ? p.contact : null,
              contactRestricted: !rights.documentsRead,
            })),
            documents: documents.map((d) =>
              d.accessLevel === 'sensitive' && !rights.documentsRead
                ? {
                    id: d.id,
                    stepId: d.stepId,
                    role: d.role,
                    accessLevel: d.accessLevel,
                    title: null,
                    restricted: true,
                  }
                : {
                    id: d.id,
                    stepId: d.stepId,
                    role: d.role,
                    accessLevel: d.accessLevel,
                    title: d.title,
                    restricted: false,
                  },
            ),
            access: {
              financeRead: rights.financeRead,
              documentsRead: rights.documentsRead,
              manage: rights.manage,
            },
          },
          request.requestId,
        );
      },
    },
    {
      method: 'GET',
      path: '/v1/organizations/{organizationId}/land-acquisitions/{acquisitionId}/financial-summary',
      auth: true,
      async handler({ identity, params, request }) {
        const { acquisition, rights, organizationId } = await requireAcquisition(identity, params);
        if (!rights.financeRead)
          throw errors.forbidden('La synthèse financière du dossier n’est pas autorisée.');
        return jsonResponse(200, await finances(organizationId, acquisition), request.requestId);
      },
    },
  ];
}
