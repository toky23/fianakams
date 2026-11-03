import type { Membership } from '../organization/model.js';
import type { AcquisitionStep, LandAcquisition } from './model.js';

export interface AcquisitionRights {
  readonly read: boolean;
  readonly manage: boolean;
  readonly central: boolean;
  readonly financeRead: boolean;
  readonly documentsRead: boolean;
}

/** Droits séparés ; aucun n'est accordé par défaut à un employé. */
export function acquisitionRights(membership: Membership): AcquisitionRights {
  const has = (p: Membership['permissions'][number]) => membership.permissions.includes(p);
  return {
    read: has('acquisition.read'),
    manage: has('acquisition.manage'),
    central: has('acquisition.central'),
    financeRead: has('acquisition.finance.read'),
    documentsRead: has('acquisition.documents.read'),
  };
}

/**
 * Portée entreprise : droit `acquisition.central` explicite. Portée ferme :
 * accès à la ferme de destination. Jamais de visibilité générale implicite.
 */
export function canSeeAcquisition(
  rights: AcquisitionRights,
  accessibleFarmIds: ReadonlySet<string>,
  acquisition: LandAcquisition,
): boolean {
  if (!rights.read) return false;
  if (acquisition.accessScope === 'organization') return rights.central;
  return acquisition.destinationFarmId !== null && accessibleFarmIds.has(acquisition.destinationFarmId);
}

const OPEN: ReadonlySet<AcquisitionStep['status']> = new Set([
  'todo',
  'in_progress',
  'waiting_third_party',
  'blocked',
]);

/** Avancement des démarches : étapes applicables terminées, sans valeur de garantie juridique. */
export function summarizeProgress(steps: readonly AcquisitionStep[], today: string) {
  const applicable = steps.filter((s) => s.status !== 'not_applicable');
  const done = applicable.filter((s) => s.status === 'done').length;
  const open = applicable.filter((s) => OPEN.has(s.status));
  const overdue = open.filter((s) => s.dueDate !== null && s.dueDate < today);
  const nextDueDate =
    open
      .map((s) => s.dueDate)
      .filter((d): d is string => d !== null)
      .sort()[0] ?? null;
  return {
    applicableSteps: applicable.length,
    doneSteps: done,
    blockedSteps: open.filter((s) => s.status === 'blocked').length,
    waitingSteps: open.filter((s) => s.status === 'waiting_third_party').length,
    overdueSteps: overdue.length,
    percentDone: applicable.length === 0 ? 0 : Math.floor((done * 100) / applicable.length),
    nextDueDate,
  };
}
