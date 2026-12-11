import { describe, expect, it } from 'vitest';
import { createFixtureRepositories, loadFixtures } from '../src/adapters/memory/fixtures.js';
import { unavailableRepositories } from '../src/adapters/unavailable.js';
import { createApp } from '../src/app.js';
import { demoWeatherProvider } from '../src/modules/weather/demo-provider.js';
import { silentLogger } from '../src/shared/logger.js';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_CE,
  EMPLOYEE_HT,
  FARM_HT,
  FIXED_NOW,
  MANAGER_HT_CE,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

const TASK_HT_1 = '00000000-0000-4000-8000-000000000801'; // assignée à EMPLOYEE_HT

describe('Signalements de souci sur une tâche (API locale)', () => {
  it('parcours complet : signalement bloquant par l’employé assigné, idempotence, visibilité tâche, traitement/résolution avec historique et aucune transition automatique de tâche', async () => {
    const { app } = await buildLocalApp();
    const issuesPath = farmPath(FARM_HT, `tasks/${TASK_HT_1}/issues`);

    // Statut initial de la tâche.
    const tasksBefore = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const initialTask = (
      body(tasksBefore).items as Array<{ id: string; status: string; hasBlockingIssue?: boolean }>
    ).find((t) => t.id === TASK_HT_1);
    if (!initialTask) throw new Error('Tâche initiale attendue');
    const initialStatus = initialTask.status;
    expect(initialTask.hasBlockingIssue ?? false).toBe(false);

    // 1. L'employé assigné signale un souci bloquant (auteur & date imposés par le serveur).
    const created = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'issue-ht-1' },
      body: {
        description: 'Vanne d’irrigation bloquée sur le secteur nord.',
        severity: 'high',
        isBlocking: true,
      },
    });
    expect(created.status).toBe(201);
    const issue = body(created);
    const issueId = issue.id as string;
    expect(issue.authorUserId).toBe(EMPLOYEE_HT);
    expect(issue.createdAt).toBe(FIXED_NOW.toISOString());
    expect(issue.status).toBe('open');
    expect(issue.isBlocking).toBe(true);
    expect(issue.severity).toBe('high');
    expect(issue.history).toHaveLength(1);

    // 2. Réessai idempotent avec même clé + même corps -> 200 sans doublon.
    const replay = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'issue-ht-1' },
      body: {
        description: 'Vanne d’irrigation bloquée sur le secteur nord.',
        severity: 'high',
        isBlocking: true,
      },
    });
    expect(replay.status).toBe(200);
    expect(body(replay).id).toBe(issueId);

    // Même clé + corps différent -> 409 CONFLICT.
    const replayConflict = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'issue-ht-1' },
      body: {
        description: 'Autre description différente.',
        severity: 'low',
        isBlocking: false,
      },
    });
    expect(replayConflict.status).toBe(409);

    // 3. La tâche affiche hasBlockingIssue = true sans aucun changement automatique de son statut.
    const tasksWithIssue = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const taskAfterCreate = (
      body(tasksWithIssue).items as Array<{
        id: string;
        status: string;
        hasBlockingIssue: boolean;
        openBlockingIssuesCount: number;
      }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskAfterCreate?.status).toBe(initialStatus);
    expect(taskAfterCreate?.hasBlockingIssue).toBe(true);
    expect(taskAfterCreate?.openBlockingIssuesCount).toBe(1);

    // L'employé assigné et le manager voient exactement 1 signalement (pas de doublon).
    const listEmployee = await call(app, issuesPath, { userId: EMPLOYEE_HT });
    expect(listEmployee.status).toBe(200);
    expect(body(listEmployee).items).toHaveLength(1);

    const listManager = await call(app, issuesPath, { userId: MANAGER_HT_CE });
    expect(listManager.status).toBe(200);
    expect(body(listManager).items).toHaveLength(1);

    // 4. Le manager met le signalement en traitement (`in_progress`) avec note et historique.
    const inProgress = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { status: 'in_progress', note: 'Pièce de rechange commandée, intervention prévue à 14h.' },
    });
    expect(inProgress.status).toBe(200);
    expect(body(inProgress).status).toBe('in_progress');
    expect(body(inProgress).handledByUserId).toBe(MANAGER_HT_CE);
    expect(body(inProgress).resolvedAt).toBeNull();
    expect(body(inProgress).history).toHaveLength(2);

    // Toujours bloquant tant qu'il n'est pas résolu ; statut de tâche inchangé.
    const tasksInProgress = await call(app, farmPath(FARM_HT, 'tasks'), { userId: ADMIN_A });
    const taskDuringHandle = (
      body(tasksInProgress).items as Array<{ id: string; status: string; hasBlockingIssue: boolean }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskDuringHandle?.status).toBe(initialStatus);
    expect(taskDuringHandle?.hasBlockingIssue).toBe(true);

    // 5. L'admin autorisé de l'organisation résout le signalement.
    const resolved = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: ADMIN_A,
      body: { status: 'resolved', note: 'Vanne remplacée et testée.' },
    });
    expect(resolved.status).toBe(200);
    expect(body(resolved).status).toBe('resolved');
    expect(body(resolved).handledByUserId).toBe(ADMIN_A);
    expect(body(resolved).resolvedAt).toBe(FIXED_NOW.toISOString());
    const history = body(resolved).history as Array<{ status: string; changedByUserId: string }>;
    expect(history.map((h) => h.status)).toEqual(['open', 'in_progress', 'resolved']);
    expect(history.map((h) => h.changedByUserId)).toEqual([EMPLOYEE_HT, MANAGER_HT_CE, ADMIN_A]);

    // Après résolution : hasBlockingIssue n'est plus actif, statut de tâche toujours inchangé.
    const tasksAfterResolve = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const taskFinal = (
      body(tasksAfterResolve).items as Array<{
        id: string;
        status: string;
        hasBlockingIssue?: boolean;
        openBlockingIssuesCount?: number;
      }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskFinal?.status).toBe(initialStatus);
    expect(taskFinal?.hasBlockingIssue ?? false).toBe(false);
    expect(taskFinal?.openBlockingIssuesCount ?? 0).toBe(0);

    // Un signalement déjà résolu ne peut plus être modifié -> 409.
    const alreadyResolved = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { status: 'in_progress', note: 'Réouverture interdite' },
    });
    expect(alreadyResolved.status).toBe(409);
  });

  it('applique strictement les permissions : assigné seul pour créer, manager/admin de la ferme pour traiter, 404 hors ferme/org', async () => {
    const { app } = await buildLocalApp();
    const issuesPath = farmPath(FARM_HT, `tasks/${TASK_HT_1}/issues`);

    // Manager ne peut pas créer à la place de l'employé assigné (403).
    const managerCreate = await call(app, issuesPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'mgr-create' },
      body: { description: 'Test manager', severity: 'low', isBlocking: false },
    });
    expect(managerCreate.status).toBe(403);

    // Employé d'une autre ferme (EMPLOYEE_CE) et autre org (ADMIN_B) -> 404.
    const otherFarmCreate = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_CE,
      headers: { 'idempotency-key': 'other-farm-create' },
      body: { description: 'Hors ferme', severity: 'low', isBlocking: false },
    });
    expect(otherFarmCreate.status).toBe(404);

    const otherOrgList = await call(app, issuesPath, { userId: ADMIN_B });
    expect(otherOrgList.status).toBe(404);

    // Création légitime par l'employé assigné.
    const created = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'perm-issue-1' },
      body: { description: 'Outil cassé', severity: 'medium', isBlocking: false },
    });
    expect(created.status).toBe(201);
    const issueId = body(created).id as string;

    // L'employé assigné ne peut pas traiter ni résoudre (403).
    const employeeResolve = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      body: { status: 'resolved' },
    });
    expect(employeeResolve.status).toBe(403);

    // Autre ferme / autre org ne peut pas traiter (404).
    const otherFarmResolve = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: EMPLOYEE_CE,
      body: { status: 'resolved' },
    });
    expect(otherFarmResolve.status).toBe(404);

    const otherOrgResolve = await call(app, `${issuesPath}/${issueId}/status`, {
      method: 'POST',
      userId: ADMIN_B,
      body: { status: 'resolved' },
    });
    expect(otherOrgResolve.status).toBe(404);
  });

  it('filtre par auteur après réaffectation (liste et badge/compteur), autorise le rejeu idempotent après clôture et garde GET /tasks fonctionnel sans adaptateur signalements', async () => {
    const data = await loadFixtures();
    // On rend aussi EMPLOYEE_CE affecté à FARM_HT pour simuler une réaffectation intra-ferme.
    const secondEmployeeMembership = data.memberships.find((m) => m.userId === EMPLOYEE_CE);
    if (!secondEmployeeMembership) throw new Error('Membership EMPLOYEE_CE attendu');
    const orgA = data.organizations[0]?.id;
    if (!orgA) throw new Error('Organisation A attendue');
    data.farmAssignments.push({
      id: '00000000-0000-4000-8000-000000009999',
      organizationId: orgA,
      farmId: FARM_HT,
      membershipId: secondEmployeeMembership.id,
      roles: ['worker'],
      financeAccess: 'none',
      status: 'active',
    });

    const repositories = createFixtureRepositories(data);
    const mutableTasks = await repositories.tasks.listTasks(orgA, FARM_HT);
    const targetTask = mutableTasks.find((t) => t.id === TASK_HT_1) as {
      id: string;
      assigneeUserId: string;
      status: string;
    };
    const silentLogger = { log: () => {} };
    const app = createApp({
      mode: 'local',
      repositories,
      weather: demoWeatherProvider([]),
      logger: silentLogger,
      now: () => FIXED_NOW,
    });

    const issuesPath = farmPath(FARM_HT, `tasks/${TASK_HT_1}/issues`);

    // 1. EMPLOYEE_HT crée un signalement bloquant.
    const created = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'reassign-issue-1' },
      body: { description: 'Blocage initial de l’ancien assigné', severity: 'critical', isBlocking: true },
    });
    expect(created.status).toBe(201);
    const issueId = body(created).id as string;

    // 2. Avant réaffectation, EMPLOYEE_CE (non assigné) ne voit pas d'agrégat bloquant sur GET /tasks.
    const tasksOtherEmp = await call(app, farmPath(FARM_HT, 'tasks'), { userId: EMPLOYEE_CE });
    const taskForOtherEmp = (
      body(tasksOtherEmp).items as Array<{ id: string; hasBlockingIssue?: boolean }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskForOtherEmp?.hasBlockingIssue ?? false).toBe(false);

    // 3. Réaffectation de la tâche à EMPLOYEE_CE :
    //    - EMPLOYEE_CE (nouvel assigné) ne voit pas les signalements de l'ancien assigné ni le badge ;
    //    - EMPLOYEE_HT (ancien assigné) n'a plus accès (403) ;
    //    - MANAGER_HT_CE continue de voir le signalement et le badge bloquant.
    targetTask.assigneeUserId = EMPLOYEE_CE;

    const listNewAssignee = await call(app, issuesPath, { userId: EMPLOYEE_CE });
    expect(listNewAssignee.status).toBe(200);
    expect(body(listNewAssignee).items).toHaveLength(0);

    const tasksNewAssignee = await call(app, farmPath(FARM_HT, 'tasks'), { userId: EMPLOYEE_CE });
    const taskForNewAssignee = (
      body(tasksNewAssignee).items as Array<{ id: string; hasBlockingIssue?: boolean }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskForNewAssignee?.hasBlockingIssue ?? false).toBe(false);

    const listOldAssignee = await call(app, issuesPath, { userId: EMPLOYEE_HT });
    expect(listOldAssignee.status).toBe(403);

    const listManager = await call(app, issuesPath, { userId: MANAGER_HT_CE });
    expect(listManager.status).toBe(200);
    expect(body(listManager).items).toHaveLength(1);

    const tasksManager = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const taskForManager = (
      body(tasksManager).items as Array<{ id: string; hasBlockingIssue?: boolean }>
    ).find((t) => t.id === TASK_HT_1);
    expect(taskForManager?.hasBlockingIssue).toBe(true);

    // 4. Clôture de la tâche (`done`) :
    //    - le rejeu idempotent de la clé déjà réussie (par EMPLOYEE_HT réaffecté) reste 200 sans doublon ;
    //    - une nouvelle clé sur cette tâche terminée renvoie 422.
    targetTask.assigneeUserId = EMPLOYEE_HT;
    targetTask.status = 'done';

    const replayAfterDone = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'reassign-issue-1' },
      body: { description: 'Blocage initial de l’ancien assigné', severity: 'critical', isBlocking: true },
    });
    expect(replayAfterDone.status).toBe(200);
    expect(body(replayAfterDone).id).toBe(issueId);

    const newAfterDone = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'new-after-done' },
      body: { description: 'Nouveau souci après clôture', severity: 'low', isBlocking: false },
    });
    expect(newAfterDone.status).toBe(422);

    // 5. GET /tasks reste fonctionnel (200) même si l'adaptateur signalements renvoie 501 NOT_IMPLEMENTED.
    const appWithoutIssues = createApp({
      mode: 'local',
      repositories: { ...repositories, taskIssues: unavailableRepositories.taskIssues },
      weather: demoWeatherProvider([]),
      logger: silentLogger,
      now: () => FIXED_NOW,
    });
    const tasksNoAdapter = await call(appWithoutIssues, farmPath(FARM_HT, 'tasks'), {
      userId: MANAGER_HT_CE,
    });
    expect(tasksNoAdapter.status).toBe(200);
    const issuesNoAdapter = await call(appWithoutIssues, issuesPath, { userId: MANAGER_HT_CE });
    expect(issuesNoAdapter.status).toBe(501);
  });

  it('émet une alerte interne unique aux manager/admin de la ferme sans détail privé, sans doublon sur rejeu, et supporte lu/non lu', async () => {
    const { app } = await buildLocalApp();
    const issuesPath = farmPath(FARM_HT, `tasks/${TASK_HT_1}/issues`);
    const notificationsPath = `/v1/organizations/00000000-0000-4000-8000-000000000001/notifications`;

    // Création d'un signalement bloquant contenant un détail privé sensible.
    const secretDetail = 'Code coffre local 987654 — fuite pompe nord';
    const created = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'notif-issue-1' },
      body: { description: secretDetail, severity: 'high', isBlocking: true },
    });
    expect(created.status).toBe(201);

    // Rejeu idempotent -> ne doit créer aucun doublon de notification.
    const replay = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'notif-issue-1' },
      body: { description: secretDetail, severity: 'high', isBlocking: true },
    });
    expect(replay.status).toBe(200);

    // Manager et Admin de la ferme reçoivent chacun exactement 1 alerte non lue, sans aucun détail privé.
    for (const reviewerId of [MANAGER_HT_CE, ADMIN_A]) {
      const res = await call(app, notificationsPath, { userId: reviewerId });
      expect(res.status).toBe(200);
      const alerts = (
        body(res).items as Array<{
          id: string;
          farmId: string | null;
          taskId?: string;
          kind?: string;
          title: string;
          read: boolean;
        }>
      ).filter((n) => n.kind === 'task_issue');
      expect(alerts).toHaveLength(1);
      const alert = alerts[0];
      if (!alert) throw new Error('Alerte attendue');
      expect(alert.farmId).toBe(FARM_HT);
      expect(alert.taskId).toBe(TASK_HT_1);
      expect(alert.read).toBe(false);
      expect(alert.title).not.toContain('987654');
      expect(alert.title).not.toContain('pompe');
      expect(alert.title).not.toContain(EMPLOYEE_HT);
    }

    // L'employé assigné et l'employé d'une autre ferme ne reçoivent aucune alerte task_issue.
    for (const nonManagerId of [EMPLOYEE_HT, EMPLOYEE_CE]) {
      const res = await call(app, notificationsPath, { userId: nonManagerId });
      expect(res.status).toBe(200);
      const alerts = (body(res).items as Array<{ kind?: string }>).filter((n) => n.kind === 'task_issue');
      expect(alerts).toHaveLength(0);
    }

    // Autre organisation -> 404.
    const otherOrgRes = await call(app, notificationsPath, { userId: ADMIN_B });
    expect(otherOrgRes.status).toBe(404);

    // Marquage lu par le manager -> 200 (read: true) ; refus 404 pour un autre utilisateur.
    const managerNotifs = await call(app, notificationsPath, { userId: MANAGER_HT_CE });
    const managerAlert = (body(managerNotifs).items as Array<{ id: string; kind?: string }>).find(
      (n) => n.kind === 'task_issue',
    );
    if (!managerAlert) throw new Error('Alerte manager attendue');

    const foreignMark = await call(app, `${notificationsPath}/${managerAlert.id}/read`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(foreignMark.status).toBe(404);

    const marked = await call(app, `${notificationsPath}/${managerAlert.id}/read`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
    });
    expect(marked.status).toBe(200);
    expect(body(marked).read).toBe(true);
  });

  it('rattrapage d’alerte sur rejeu idempotent : dédoublonnage par signalement/destinataire et recalcul des accès actuels', async () => {
    const data = await loadFixtures();
    const baseRepos = createFixtureRepositories(data);
    let failAlerts = true;
    let revokeManager = false;

    const app = createApp({
      repositories: {
        ...baseRepos,
        organizations: {
          ...baseRepos.organizations,
          async listActiveMembershipsForOrganization(organizationId: string) {
            const fn = baseRepos.organizations.listActiveMembershipsForOrganization;
            if (!fn) throw new Error('listActiveMembershipsForOrganization manquant');
            const list = await fn(organizationId);
            return revokeManager ? list.filter((m) => m.userId !== MANAGER_HT_CE) : list;
          },
        },
        notifications: {
          ...baseRepos.notifications,
          async createTaskIssueAlerts(input) {
            if (failAlerts) {
              throw new Error('Panne transitoire de création d’alerte');
            }
            const fn = baseRepos.notifications.createTaskIssueAlerts;
            if (!fn) throw new Error('createTaskIssueAlerts manquant');
            return fn(input);
          },
        },
      },
      mode: 'local',
      logger: silentLogger,
      weather: demoWeatherProvider([]),
      now: () => FIXED_NOW,
    });

    const issuesPath = farmPath(FARM_HT, `tasks/${TASK_HT_1}/issues`);
    const notificationsPath = '/v1/organizations/00000000-0000-4000-8000-000000000001/notifications';

    // 1. Première tentative : le signalement est enregistré mais l'alerte échoue.
    const first = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'idem-alert-retry-1' },
      body: {
        description: 'Fuite sur le tuyau principal.',
        severity: 'high',
        isBlocking: true,
      },
    });
    expect(first.status).toBe(500);

    // 2. Le manager perd son accès avant le rejeu ; la panne est résolue.
    failAlerts = false;
    revokeManager = true;

    const replay = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'idem-alert-retry-1' },
      body: {
        description: 'Fuite sur le tuyau principal.',
        severity: 'high',
        isBlocking: true,
      },
    });
    expect(replay.status).toBe(200);

    // L'admin encore autorisé reçoit exactement 1 alerte rattrapée.
    const adminRes = await call(app, notificationsPath, { userId: ADMIN_A });
    expect(adminRes.status).toBe(200);
    const adminAlerts = (body(adminRes).items as Array<{ kind?: string; taskId?: string }>).filter(
      (n) => n.kind === 'task_issue',
    );
    expect(adminAlerts).toHaveLength(1);
    expect(adminAlerts[0]?.taskId).toBe(TASK_HT_1);

    // Le manager révoqué n'a pas été notifié lors du rejeu.
    const managerRes = await call(app, notificationsPath, { userId: MANAGER_HT_CE });
    expect(managerRes.status).toBe(200);
    const managerAlerts = (body(managerRes).items as Array<{ kind?: string }>).filter(
      (n) => n.kind === 'task_issue',
    );
    expect(managerAlerts).toHaveLength(0);

    // Un second rejeu ne crée aucun doublon pour l'admin.
    const replay2 = await call(app, issuesPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'idem-alert-retry-1' },
      body: {
        description: 'Fuite sur le tuyau principal.',
        severity: 'high',
        isBlocking: true,
      },
    });
    expect(replay2.status).toBe(200);
    const adminRes2 = await call(app, notificationsPath, { userId: ADMIN_A });
    const adminAlerts2 = (body(adminRes2).items as Array<{ kind?: string }>).filter(
      (n) => n.kind === 'task_issue',
    );
    expect(adminAlerts2).toHaveLength(1);
  });

  it('une alerte task_issue malformée (sans ferme ou sans tâche) n’est jamais exposée ni marquée lue', async () => {
    const data = await loadFixtures();
    const malformedNoFarmId = '00000000-0000-4000-8000-000000009901';
    const malformedNoTaskId = '00000000-0000-4000-8000-000000009902';
    data.notifications.push(
      {
        id: malformedNoFarmId,
        organizationId: '00000000-0000-4000-8000-000000000001',
        farmId: null,
        recipientUserId: MANAGER_HT_CE,
        title: 'Alerte malformée sans ferme',
        createdAt: FIXED_NOW.toISOString(),
        read: false,
        taskId: TASK_HT_1,
        kind: 'task_issue',
      },
      {
        id: malformedNoTaskId,
        organizationId: '00000000-0000-4000-8000-000000000001',
        farmId: FARM_HT,
        recipientUserId: MANAGER_HT_CE,
        title: 'Alerte malformée sans tâche',
        createdAt: FIXED_NOW.toISOString(),
        read: false,
        kind: 'task_issue',
      },
    );

    const app = createApp({
      repositories: createFixtureRepositories(data),
      mode: 'local',
      logger: silentLogger,
      weather: demoWeatherProvider([]),
      now: () => FIXED_NOW,
    });
    const notificationsPath = '/v1/organizations/00000000-0000-4000-8000-000000000001/notifications';

    const listRes = await call(app, notificationsPath, { userId: MANAGER_HT_CE });
    expect(listRes.status).toBe(200);
    const ids = (body(listRes).items as Array<{ id: string }>).map((n) => n.id);
    expect(ids).not.toContain(malformedNoFarmId);
    expect(ids).not.toContain(malformedNoTaskId);

    for (const badId of [malformedNoFarmId, malformedNoTaskId]) {
      const readRes = await call(app, `${notificationsPath}/${badId}/read`, {
        method: 'POST',
        userId: MANAGER_HT_CE,
      });
      expect(readRes.status).toBe(404);
    }
  });
});
