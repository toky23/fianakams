import type { Repositories } from '../app.js';
import { errors } from '../shared/errors.js';

const MESSAGE = 'Persistance DynamoDB pas encore implémentée (prévue à l’étape 1).';

function unavailable(): never {
  throw errors.notImplemented(MESSAGE);
}

/** Utilisé dans AWS tant que les adaptateurs DynamoDB n'existent pas : aucune donnée fictive n'y est embarquée. */
export const unavailableRepositories: Repositories = {
  organizations: {
    listActiveMembershipsForUser: async () => unavailable(),
    findActiveMembership: async () => unavailable(),
    getOrganization: async () => unavailable(),
  },
  farms: {
    listFarms: async () => unavailable(),
    listAssignmentsForMembership: async () => unavailable(),
    listMembers: async () => unavailable(),
    listLands: async () => unavailable(),
  },
  crops: {
    listPlots: async () => unavailable(),
    listPlotCycles: async () => unavailable(),
    openPlotCycle: async () => unavailable(),
    closePlotCycle: async () => unavailable(),
  },
  livestock: { listBatches: async () => unavailable() },
  tasks: { listTasks: async () => unavailable() },
  taskReports: {
    findReportByTask: async () => unavailable(),
    submitReport: async () => unavailable(),
    confirmPhotoUpload: async () => unavailable(),
    reviewReport: async () => unavailable(),
  },
  taskIssues: {
    listIssuesForTask: async () => unavailable(),
    countOpenBlockingIssuesByTask: async () => unavailable(),
    createIssue: async () => unavailable(),
    updateIssueStatus: async () => unavailable(),
  },
  notifications: { listForRecipient: async () => unavailable() },
  weatherRules: { listRules: async () => unavailable() },
  acquisitions: {
    listAcquisitions: async () => unavailable(),
    listSteps: async () => unavailable(),
    listFollowUps: async () => unavailable(),
    listParties: async () => unavailable(),
    listAgreements: async () => unavailable(),
    listDocuments: async () => unavailable(),
    listBudgets: async () => unavailable(),
  },
  ledger: {
    listDocumentsForAcquisition: async () => unavailable(),
    listSettlements: async () => unavailable(),
    listAdvanceReimbursements: async () => unavailable(),
  },
};
