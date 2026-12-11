import { randomUUID } from 'node:crypto';
import { readFile } from 'node:fs/promises';
import { z } from 'zod';
import type { Repositories } from '../../app.js';
import {
  AcquisitionAgreementSchema,
  AcquisitionBudgetSchema,
  AcquisitionDocumentSchema,
  AcquisitionFollowUpSchema,
  AcquisitionPartySchema,
  AcquisitionStepSchema,
  LandAcquisitionSchema,
  StepTemplateSchema,
} from '../../modules/acquisitions/model.js';
import { type CropCycle, CropCycleSchema, type Plot, PlotSchema } from '../../modules/crops/model.js';
import { FarmAssignmentSchema, FarmSchema, LandSchema } from '../../modules/farms/model.js';
import {
  AdvanceReimbursementSchema,
  BusinessDocumentSchema,
  SettlementSchema,
} from '../../modules/finance/ledger.js';
import { AnimalBatchSchema } from '../../modules/livestock/model.js';
import { NotificationSchema, type Notification } from '../../modules/notifications/model.js';
import { errors } from '../../shared/errors.js';
import { MembershipSchema, OrganizationSchema } from '../../modules/organization/model.js';
import { TaskSchema } from '../../modules/tasks/model.js';
import { createMemoryTaskIssuesRepository } from './task-issues.js';
import { createMemoryTaskReportsRepository } from './task-reports.js';
import { WeatherDemoEntrySchema } from '../../modules/weather/demo-provider.js';
import { WeatherRuleSchema } from '../../modules/weather/model.js';
import { parseDecimal, sumDecimals } from '../../shared/decimal.js';
import { UuidSchema } from '../../shared/schemas.js';

export const FixtureDataSchema = z.strictObject({
  fixtureVersion: z.literal(2),
  notice: z.string().min(1),
  defaultUserId: UuidSchema,
  users: z.array(z.strictObject({ id: UuidSchema, displayName: z.string().min(1), email: z.email() })),
  organizations: z.array(OrganizationSchema.extend({ isFictitious: z.literal(true) })),
  memberships: z.array(MembershipSchema),
  farms: z.array(FarmSchema.extend({ isFictitious: z.literal(true) })),
  farmAssignments: z.array(FarmAssignmentSchema),
  lands: z.array(LandSchema),
  cashAccounts: z.array(
    z.strictObject({
      id: UuidSchema,
      organizationId: UuidSchema,
      scope: z.enum(['organization', 'farm']),
      farmId: UuidSchema.nullable(),
      name: z.string().min(1),
      type: z.enum(['cash', 'bank', 'mobile_money']),
      status: z.enum(['active', 'archived']),
    }),
  ),
  plots: z.array(PlotSchema),
  cropCycles: z.array(CropCycleSchema),
  animalBatches: z.array(AnimalBatchSchema),
  tasks: z.array(TaskSchema),
  notifications: z.array(NotificationSchema),
  weatherDemo: z.array(WeatherDemoEntrySchema),
  weatherRules: z.array(WeatherRuleSchema),
  acquisitionStepTemplates: z.array(StepTemplateSchema),
  landAcquisitions: z.array(LandAcquisitionSchema.extend({ isFictitious: z.literal(true) })),
  acquisitionParties: z.array(AcquisitionPartySchema),
  acquisitionAgreements: z.array(AcquisitionAgreementSchema),
  acquisitionSteps: z.array(AcquisitionStepSchema),
  acquisitionFollowUps: z.array(AcquisitionFollowUpSchema),
  acquisitionDocuments: z.array(AcquisitionDocumentSchema),
  acquisitionBudgets: z.array(AcquisitionBudgetSchema),
  financeDocuments: z.array(BusinessDocumentSchema),
  settlements: z.array(SettlementSchema),
  advanceReimbursements: z.array(AdvanceReimbursementSchema),
});
export type FixtureData = z.infer<typeof FixtureDataSchema>;

/**
 * Invariants relationnels : identifiants uniques, aucune relation entre
 * entreprises ou entre fermes, surfaces des parcelles contenues dans le terrain.
 */
export function checkFixtureIntegrity(data: FixtureData): string[] {
  const problems: string[] = [];
  const all = Object.values(data).flatMap((v) => (Array.isArray(v) ? (v as Array<{ id?: unknown }>) : []));
  const ids = all.map((e) => e.id).filter((id): id is string => typeof id === 'string');
  if (new Set(ids).size !== ids.length) problems.push('Identifiants dupliqués.');

  const farmById = new Map(data.farms.map((f) => [f.id, f]));
  const sameFarm = (label: string, entity: { organizationId: string; farmId: string | null }) => {
    if (entity.farmId === null) return;
    const farm = farmById.get(entity.farmId);
    if (!farm || farm.organizationId !== entity.organizationId)
      problems.push(`${label} : ferme hors entreprise.`);
  };
  const membershipById = new Map(data.memberships.map((m) => [m.id, m]));
  for (const a of data.farmAssignments) {
    sameFarm(`Affectation ${a.id}`, a);
    if (membershipById.get(a.membershipId)?.organizationId !== a.organizationId) {
      problems.push(`Affectation ${a.id} : adhésion hors entreprise.`);
    }
  }
  for (const land of data.lands) sameFarm(`Terrain ${land.id}`, land);
  for (const account of data.cashAccounts) {
    if ((account.scope === 'farm') !== (account.farmId !== null))
      problems.push(`Compte ${account.id} : portée.`);
    sameFarm(`Compte ${account.id}`, account);
  }
  for (const batch of data.animalBatches) sameFarm(`Lot ${batch.id}`, batch);
  for (const task of data.tasks) sameFarm(`Tâche ${task.id}`, task);
  for (const n of data.notifications) sameFarm(`Notification ${n.id}`, n);
  for (const rule of data.weatherRules) sameFarm(`Règle ${rule.id}`, rule);

  for (const land of data.lands) {
    const plots = data.plots.filter((p) => p.landId === land.id && p.status === 'active');
    if (sumDecimals(plots.map((p) => p.surfaceHa)) > parseDecimal(land.surfaceHa)) {
      problems.push(`Terrain ${land.id} : parcelles supérieures à sa surface.`);
    }
  }
  for (const plot of data.plots) {
    const land = data.lands.find((l) => l.id === plot.landId);
    if (!land || land.farmId !== plot.farmId || land.organizationId !== plot.organizationId) {
      problems.push(`Parcelle ${plot.id} : terrain d’une autre ferme.`);
    }
    if (plot.activeCycleId) {
      const cycle = data.cropCycles.find((c) => c.id === plot.activeCycleId);
      if (!cycle || cycle.plotId !== plot.id || cycle.farmId !== plot.farmId) {
        problems.push(`Parcelle ${plot.id} : cycle actif incohérent.`);
      }
    }
  }
  for (const cycle of data.cropCycles) {
    const plot = data.plots.find((p) => p.id === cycle.plotId);
    if (!plot || plot.farmId !== cycle.farmId)
      problems.push(`Cycle ${cycle.id} : parcelle d’une autre ferme.`);
  }
  for (const entry of data.weatherDemo) {
    if (!farmById.has(entry.farmId)) problems.push(`Météo démo ${entry.id} : ferme inconnue.`);
    if (entry.landId && data.lands.find((l) => l.id === entry.landId)?.farmId !== entry.farmId) {
      problems.push(`Météo démo ${entry.id} : terrain d’une autre ferme.`);
    }
  }

  const acquisitionById = new Map(data.landAcquisitions.map((a) => [a.id, a]));
  for (const a of data.landAcquisitions) {
    sameFarm(`Acquisition ${a.id}`, { organizationId: a.organizationId, farmId: a.destinationFarmId });
    if (a.accessScope === 'farm' && a.destinationFarmId === null)
      problems.push(`Acquisition ${a.id} : portée.`);
    if (a.landId && data.lands.find((l) => l.id === a.landId)?.farmId !== a.destinationFarmId) {
      problems.push(`Acquisition ${a.id} : terrain lié hors ferme de destination.`);
    }
  }
  const children = [
    ...data.acquisitionParties,
    ...data.acquisitionAgreements,
    ...data.acquisitionSteps,
    ...data.acquisitionFollowUps,
    ...data.acquisitionDocuments,
    ...data.acquisitionBudgets,
  ];
  for (const c of children)
    if (!acquisitionById.has(c.acquisitionId)) problems.push(`${c.id} : dossier inconnu.`);
  const stepById = new Map(data.acquisitionSteps.map((s) => [s.id, s]));
  for (const c of [...data.acquisitionFollowUps, ...data.acquisitionDocuments]) {
    if (c.stepId && stepById.get(c.stepId)?.acquisitionId !== c.acquisitionId)
      problems.push(`${c.id} : étape d’un autre dossier.`);
  }
  for (const doc of data.financeDocuments) {
    if (acquisitionById.get(doc.acquisitionId)?.organizationId !== doc.organizationId) {
      problems.push(`Document ${doc.id} : dossier hors entreprise.`);
    }
    if (doc.acquisitionStepId && stepById.get(doc.acquisitionStepId)?.acquisitionId !== doc.acquisitionId) {
      problems.push(`Document ${doc.id} : étape d’un autre dossier.`);
    }
  }
  const documentById = new Map(data.financeDocuments.map((d) => [d.id, d]));
  for (const s of data.settlements) {
    const doc = documentById.get(s.documentId);
    if (!doc || doc.organizationId !== s.organizationId)
      problems.push(`Règlement ${s.id} : document inconnu.`);
  }
  for (const doc of data.financeDocuments.filter((d) => d.nature === 'acquisition_fee')) {
    const paid = data.settlements.filter((s) => s.documentId === doc.id && s.kind === 'payment');
    if (paid.reduce((sum, s) => sum + s.amountMinor, 0) > doc.amountMinor)
      problems.push(`Document ${doc.id} : surpayé.`);
  }
  for (const r of data.advanceReimbursements) {
    const s = data.settlements.find((x) => x.id === r.settlementId);
    if (
      !s ||
      s.paidBy.kind !== 'member_advance' ||
      s.paidBy.userId !== r.userId ||
      r.amountMinor > s.amountMinor
    ) {
      problems.push(`Remboursement ${r.id} : avance incohérente.`);
    }
  }
  return problems;
}

export const DEFAULT_FIXTURE_URL = new URL('../../../../fixtures/demo.json', import.meta.url);

export async function loadFixtures(url: URL = DEFAULT_FIXTURE_URL): Promise<FixtureData> {
  const raw: unknown = JSON.parse(await readFile(url, 'utf8'));
  const data = FixtureDataSchema.parse(raw);
  const problems = checkFixtureIntegrity(data);
  if (problems.length > 0) throw new Error(`Données fictives incohérentes :\n${problems.join('\n')}`);
  return data;
}

function byNameThenId<T extends { name: string; id: string }>(a: T, b: T): number {
  return a.name.localeCompare(b.name, 'fr') || a.id.localeCompare(b.id);
}

const inFarm = (organizationId: string, farmId: string) => (e: { organizationId: string; farmId: string }) =>
  e.organizationId === organizationId && e.farmId === farmId;

/** Adaptateurs mémoire (données fictives), réservés au mode local. */
export function createFixtureRepositories(data: FixtureData): Repositories {
  const tasks = data.tasks.map((task) => ({ ...task }));
  const plotsList: Plot[] = data.plots.map((plot) => ({ ...plot }));
  const cropCyclesList: CropCycle[] = data.cropCycles.map((cycle) => ({
    ...cycle,
    actualEndDate: cycle.actualEndDate ?? null,
  }));
  const plotLocks = new Map<string, Promise<void>>();
  const openCycleIdempotency = new Map<string, { fingerprint: string; cycleId: string }>();
  const closeCycleIdempotency = new Map<string, { actualEndDate: string; cycleId: string }>();

  async function withPlotLock<T>(plotKey: string, action: () => Promise<T>): Promise<T> {
    const previous = plotLocks.get(plotKey) ?? Promise.resolve();
    let release!: () => void;
    const current = new Promise<void>((resolve) => {
      release = resolve;
    });
    const tail = previous.then(() => current);
    plotLocks.set(plotKey, tail);
    await previous;
    try {
      return await action();
    } finally {
      release();
      if (plotLocks.get(plotKey) === tail) {
        plotLocks.delete(plotKey);
      }
    }
  }

  const compareCycles = (a: CropCycle, b: CropCycle): number => {
    if (a.status === 'active' && b.status !== 'active') return -1;
    if (b.status === 'active' && a.status !== 'active') return 1;
    const aStart = a.actualStartDate ?? a.plannedStartDate;
    const bStart = b.actualStartDate ?? b.plannedStartDate;
    return (
      bStart.localeCompare(aStart) ||
      b.plannedStartDate.localeCompare(a.plannedStartDate) ||
      a.id.localeCompare(b.id)
    );
  };

  const taskReports = createMemoryTaskReportsRepository(tasks);
  const taskIssues = createMemoryTaskIssuesRepository();
  const notificationsList: Notification[] = data.notifications.map((n) => ({ ...n }));
  const alertKeys = new Set<string>();
  return {
    organizations: {
      async listActiveMembershipsForUser(userId) {
        return data.memberships.filter((m) => m.userId === userId && m.status === 'active');
      },
      async listActiveMembershipsForOrganization(organizationId) {
        return data.memberships.filter((m) => m.organizationId === organizationId && m.status === 'active');
      },
      async findActiveMembership(organizationId, userId) {
        return (
          data.memberships.find(
            (m) => m.organizationId === organizationId && m.userId === userId && m.status === 'active',
          ) ?? null
        );
      },
      async getOrganization(organizationId) {
        return data.organizations.find((o) => o.id === organizationId) ?? null;
      },
    },
    farms: {
      async listFarms(organizationId) {
        return data.farms.filter((f) => f.organizationId === organizationId).sort(byNameThenId);
      },
      async listAssignmentsForMembership(membershipId) {
        return data.farmAssignments.filter((a) => a.membershipId === membershipId);
      },
      async listMembers(organizationId, farmId) {
        return data.farmAssignments.filter(inFarm(organizationId, farmId)).flatMap((assignment) => {
          const membership = data.memberships.find((m) => m.id === assignment.membershipId);
          const user = data.users.find((u) => u.id === membership?.userId);
          return membership && user && membership.status === 'active'
            ? [
                {
                  assignment,
                  userId: user.id,
                  displayName: user.displayName,
                  organizationRoles: membership.roles,
                },
              ]
            : [];
        });
      },
      async listLands(organizationId, farmId) {
        return data.lands.filter(inFarm(organizationId, farmId)).sort(byNameThenId);
      },
    },
    crops: {
      async listPlots(organizationId, farmId) {
        return plotsList
          .filter(inFarm(organizationId, farmId))
          .map((p) => ({ ...p }))
          .sort(byNameThenId);
      },
      async listPlotCycles(organizationId, farmId, plotId) {
        return cropCyclesList
          .filter((c) => c.organizationId === organizationId && c.farmId === farmId && c.plotId === plotId)
          .map((c) => ({ ...c }))
          .sort(compareCycles);
      },
      async openPlotCycle(input) {
        const plotKey = `${input.organizationId}#${input.farmId}#${input.plotId}`;
        return withPlotLock(plotKey, async () => {
          const plotIndex = plotsList.findIndex(
            (p) =>
              p.id === input.plotId && p.organizationId === input.organizationId && p.farmId === input.farmId,
          );
          const plot = plotIndex >= 0 ? plotsList[plotIndex] : undefined;
          if (!plot) throw errors.notFound();

          const idemKey = `${plotKey}#${input.actorUserId}#${input.idempotencyKey}`;
          const fingerprint = JSON.stringify({
            species: input.species,
            variety: input.variety,
            plannedStartDate: input.plannedStartDate,
            actualStartDate: input.actualStartDate,
            plannedEndDate: input.plannedEndDate,
          });
          const previous = openCycleIdempotency.get(idemKey);
          if (previous) {
            if (previous.fingerprint !== fingerprint) {
              throw errors.conflict('Clé d’idempotence déjà utilisée avec des données différentes.');
            }
            const existing = cropCyclesList.find((c) => c.id === previous.cycleId);
            if (existing) {
              return { cycle: { ...existing }, created: false };
            }
          }

          if (plot.status !== 'active') {
            throw errors.conflict('Impossible d’ouvrir un cycle sur une parcelle archivée.');
          }
          const plotCycles = cropCyclesList.filter(
            (c) =>
              c.organizationId === input.organizationId &&
              c.farmId === input.farmId &&
              c.plotId === input.plotId,
          );
          const alreadyActive = plotCycles.some((c) => c.status === 'active');
          if (plot.activeCycleId !== null || alreadyActive) {
            throw errors.conflict('Cette parcelle possède déjà un cycle cultural actif.');
          }

          // Chronologie : le démarrage réel d'un nouveau cycle ne peut pas précéder la dernière
          // clôture réelle connue sur la parcelle. Le même jour (>=) est autorisé.
          // Les cycles clôturés historiques sans date de clôture connue (actualEndDate === null)
          // ne bloquent pas l'ouverture.
          const latestKnownActualEndDate = plotCycles
            .filter((c) => c.status === 'closed' && c.actualEndDate !== null)
            .map((c) => c.actualEndDate as string)
            .sort()
            .at(-1);
          if (
            input.actualStartDate !== null &&
            latestKnownActualEndDate !== undefined &&
            input.actualStartDate < latestKnownActualEndDate
          ) {
            throw errors.validation({
              actualStartDate: [
                `La date de début réel doit être postérieure ou égale à la dernière clôture réelle (${latestKnownActualEndDate}).`,
              ],
            });
          }

          const cycle: CropCycle = {
            id: randomUUID(),
            organizationId: input.organizationId,
            farmId: input.farmId,
            plotId: input.plotId,
            species: input.species,
            variety: input.variety,
            plannedStartDate: input.plannedStartDate,
            actualStartDate: input.actualStartDate,
            plannedEndDate: input.plannedEndDate,
            actualEndDate: null,
            status: 'active',
          };
          cropCyclesList.push(cycle);
          plotsList[plotIndex] = { ...plot, activeCycleId: cycle.id };
          openCycleIdempotency.set(idemKey, { fingerprint, cycleId: cycle.id });
          return { cycle: { ...cycle }, created: true };
        });
      },
      async closePlotCycle(input) {
        const plotKey = `${input.organizationId}#${input.farmId}#${input.plotId}`;
        return withPlotLock(plotKey, async () => {
          const plotIndex = plotsList.findIndex(
            (p) =>
              p.id === input.plotId && p.organizationId === input.organizationId && p.farmId === input.farmId,
          );
          const plot = plotIndex >= 0 ? plotsList[plotIndex] : undefined;
          if (!plot) throw errors.notFound();

          const cycleIndex = cropCyclesList.findIndex(
            (c) =>
              c.id === input.cycleId &&
              c.organizationId === input.organizationId &&
              c.farmId === input.farmId &&
              c.plotId === input.plotId,
          );
          const cycle = cycleIndex >= 0 ? cropCyclesList[cycleIndex] : undefined;
          if (!cycle) throw errors.notFound();

          const idemKey = `${plotKey}#${input.cycleId}#${input.actorUserId}#${input.idempotencyKey}`;
          const previous = closeCycleIdempotency.get(idemKey);
          if (previous) {
            if (previous.actualEndDate !== input.actualEndDate) {
              throw errors.conflict('Clé d’idempotence déjà utilisée avec une autre date de clôture.');
            }
            return { ...cycle };
          }

          if (cycle.status !== 'active') {
            throw errors.conflict('Seul un cycle cultural actif peut être clôturé.');
          }
          const startRef = cycle.actualStartDate ?? cycle.plannedStartDate;
          if (input.actualEndDate < startRef) {
            throw errors.validation({
              actualEndDate: [`La date de clôture doit être postérieure ou égale à ${startRef}.`],
            });
          }

          const updated: CropCycle = {
            ...cycle,
            status: 'closed',
            actualEndDate: input.actualEndDate,
          };
          cropCyclesList[cycleIndex] = updated;
          if (plot.activeCycleId === cycle.id) {
            plotsList[plotIndex] = { ...plot, activeCycleId: null };
          }
          closeCycleIdempotency.set(idemKey, { actualEndDate: input.actualEndDate, cycleId: cycle.id });
          return { ...updated };
        });
      },
    },
    livestock: {
      async listBatches(organizationId, farmId) {
        return data.animalBatches.filter(inFarm(organizationId, farmId)).sort(byNameThenId);
      },
    },
    tasks: {
      async listTasks(organizationId, farmId) {
        return tasks
          .filter(inFarm(organizationId, farmId))
          .sort((a, b) => a.localDate.localeCompare(b.localDate) || a.id.localeCompare(b.id));
      },
    },
    taskReports,
    taskIssues,
    notifications: {
      async listForRecipient(organizationId, recipientUserId) {
        return notificationsList
          .filter((n) => n.organizationId === organizationId && n.recipientUserId === recipientUserId)
          .map((n) => ({ ...n }))
          .sort((a, b) => b.createdAt.localeCompare(a.createdAt) || a.id.localeCompare(b.id));
      },
      async createTaskIssueAlerts(input) {
        if (!input.farmId || !input.taskId) return;
        for (const recipientUserId of new Set(input.recipientUserIds)) {
          const dedupeKey = `${input.issueId}#${recipientUserId}`;
          if (alertKeys.has(dedupeKey)) continue;
          alertKeys.add(dedupeKey);
          notificationsList.push({
            id: randomUUID(),
            organizationId: input.organizationId,
            farmId: input.farmId,
            recipientUserId,
            title: input.title,
            createdAt: input.createdAt,
            read: false,
            taskId: input.taskId,
            kind: 'task_issue',
          });
        }
      },
      async markAsRead(organizationId, recipientUserId, notificationId, accessibleFarmIds, managedFarmIds) {
        const index = notificationsList.findIndex(
          (n) =>
            n.id === notificationId &&
            n.organizationId === organizationId &&
            n.recipientUserId === recipientUserId,
        );
        const found = index >= 0 ? notificationsList[index] : undefined;
        if (!found) throw errors.notFound();
        if (found.kind === 'task_issue') {
          if (
            typeof found.farmId !== 'string' ||
            found.farmId.length === 0 ||
            typeof found.taskId !== 'string' ||
            found.taskId.length === 0 ||
            !accessibleFarmIds.has(found.farmId) ||
            !managedFarmIds.has(found.farmId)
          ) {
            throw errors.notFound();
          }
        } else if (found.farmId !== null && !accessibleFarmIds.has(found.farmId)) {
          throw errors.notFound();
        }
        const updated: Notification = { ...found, read: true };
        notificationsList[index] = updated;
        return { ...updated };
      },
    },
    weatherRules: {
      async listRules(organizationId, farmId) {
        return data.weatherRules.filter(inFarm(organizationId, farmId));
      },
    },
    acquisitions: {
      async listAcquisitions(organizationId) {
        return data.landAcquisitions.filter((a) => a.organizationId === organizationId);
      },
      listSteps: async (id) => data.acquisitionSteps.filter((s) => s.acquisitionId === id),
      listFollowUps: async (id) => data.acquisitionFollowUps.filter((f) => f.acquisitionId === id),
      listParties: async (id) => data.acquisitionParties.filter((p) => p.acquisitionId === id),
      listAgreements: async (id) => data.acquisitionAgreements.filter((a) => a.acquisitionId === id),
      listDocuments: async (id) => data.acquisitionDocuments.filter((d) => d.acquisitionId === id),
      listBudgets: async (id) => data.acquisitionBudgets.filter((b) => b.acquisitionId === id),
    },
    ledger: {
      async listDocumentsForAcquisition(organizationId, acquisitionId) {
        return data.financeDocuments.filter(
          (d) => d.organizationId === organizationId && d.acquisitionId === acquisitionId,
        );
      },
      async listSettlements(organizationId, documentIds) {
        const ids = new Set(documentIds);
        return data.settlements.filter((s) => s.organizationId === organizationId && ids.has(s.documentId));
      },
      async listAdvanceReimbursements(organizationId, settlementIds) {
        const ids = new Set(settlementIds);
        return data.advanceReimbursements.filter(
          (r) => r.organizationId === organizationId && ids.has(r.settlementId),
        );
      },
    },
  };
}
