import { createServer, request as httpRequest, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createFixtureRepositories, loadFixtures } from '../src/adapters/memory/fixtures.js';
import { createMemoryTaskReportsRepository } from '../src/adapters/memory/task-reports.js';
import { createApp } from '../src/app.js';
import { createLocalRequestListener, LOCAL_USER_HEADER } from '../src/local/listener.js';
import { demoWeatherProvider } from '../src/modules/weather/demo-provider.js';
import type { LogFields, Logger } from '../src/shared/logger.js';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_CE,
  EMPLOYEE_HT,
  FARM_CE,
  FARM_HT,
  FIXED_NOW,
  MANAGER_HT_CE,
  MEMBER_A,
  ORG_A,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

// Toutes les données de ce fichier sont fictives (issues de fixtures/demo.json).

const TASK_HT_ASSIGNED = '00000000-0000-4000-8000-000000000801'; // Ramasser les œufs (todo, EMPLOYEE_HT)
const TASK_HT_IN_PROGRESS = '00000000-0000-4000-8000-000000000802'; // Désherber (in_progress, EMPLOYEE_HT)
const PHOTO_ID_1 = '00000000-0000-4000-8000-000000009001';
const PHOTO_ID_2 = '00000000-0000-4000-8000-000000009002';

function reportPath(farmId: string, taskId: string): string {
  return farmPath(farmId, `tasks/${taskId}/reports`);
}

function validPayload(overrides: Record<string, unknown> = {}) {
  return {
    comment: 'Collecte réalisée hors connexion puis soumise.',
    quantityNote: '42 œufs',
    photos: [
      {
        id: PHOTO_ID_1,
        fileName: 'photo-fictive-1.png',
        mimeType: 'image/png',
        sizeBytes: 68,
      },
    ],
    ...overrides,
  };
}

describe('API soumission de compte rendu de tâche avec idempotence', () => {
  it('soumet le rapport authentifié, attribue une clé S3 privée, passe la tâche à submitted et rejoue sans doublon', async () => {
    const loggedEntries: Array<{ level: string; event: string; fields?: LogFields }> = [];
    const recordingLogger: Logger = {
      log(level, event, fields) {
        loggedEntries.push({ level, event, ...(fields ? { fields } : {}) });
      },
    };
    const data = await loadFixtures();
    const app = createApp({
      mode: 'local',
      repositories: createFixtureRepositories(data),
      weather: demoWeatherProvider(data.weatherDemo),
      logger: recordingLogger,
      now: () => FIXED_NOW,
    });

    const path = reportPath(FARM_HT, TASK_HT_ASSIGNED);
    const key = 'draft-00000000-0000-4000-8000-000000007701';

    // 1re soumission : 201 Created.
    const first = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': key },
      body: validPayload(),
    });
    expect(first.status).toBe(201);
    const created = body<{
      id: string;
      organizationId: string;
      farmId: string;
      taskId: string;
      authorUserId: string;
      comment: string;
      quantityNote: string | null;
      photos: Array<{
        id: string;
        storageKey: string;
        fileName: string;
        mimeType: string;
        sizeBytes: number;
        status: string;
      }>;
      validationStatus: string;
      submittedAt: string;
    }>(first);

    expect(created.organizationId).toBe(ORG_A);
    expect(created.farmId).toBe(FARM_HT);
    expect(created.taskId).toBe(TASK_HT_ASSIGNED);
    expect(created.authorUserId).toBe(EMPLOYEE_HT);
    expect(created.validationStatus).toBe('submitted');
    expect(created.submittedAt).toBe(FIXED_NOW.toISOString());
    expect(created.photos).toHaveLength(1);
    expect(created.photos[0]).toEqual({
      id: PHOTO_ID_1,
      storageKey: `org/${ORG_A}/farms/${FARM_HT}/tasks/${TASK_HT_ASSIGNED}/attachments/${PHOTO_ID_1}`,
      fileName: 'photo-fictive-1.png',
      mimeType: 'image/png',
      sizeBytes: 68,
      status: 'pending_upload',
    });

    // La tâche passe bien à `submitted` dans GET /tasks.
    const tasksRes = await call(app, farmPath(FARM_HT, 'tasks'), { userId: EMPLOYEE_HT });
    expect(tasksRes.status).toBe(200);
    const updatedTask = body<{ items: Array<{ id: string; status: string }> }>(tasksRes).items.find(
      (t) => t.id === TASK_HT_ASSIGNED,
    );
    expect(updatedTask?.status).toBe('submitted');

    // Reprise avec la même Idempotency-Key et le même contenu : 200 OK, même rapport exact, aucun doublon.
    const retry = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': key },
      body: validPayload(),
    });
    expect(retry.status).toBe(200);
    expect(retry.body).toEqual(created);

    // Même clé d'idempotence avec un corps différent : 409 CONFLICT.
    const mismatch = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': key },
      body: validPayload({ comment: 'Texte modifié avec la même clé' }),
    });
    expect(mismatch.status).toBe(409);
    expect(body(mismatch).code).toBe('CONFLICT');

    // Clé différente sur la même tâche déjà soumise : 409 CONFLICT (pas de second rapport).
    const secondKey = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'autre-cle-idempotence' },
      body: validPayload(),
    });
    expect(secondKey.status).toBe(409);
    expect(body(secondKey).code).toBe('CONFLICT');

    // Aucun contenu métier ni octet dans les journaux.
    const serializedLogs = JSON.stringify(loggedEntries);
    expect(serializedLogs).not.toContain('Collecte réalisée');
    expect(serializedLogs).not.toContain('photo-fictive-1.png');
    expect(serializedLogs).not.toContain(PHOTO_ID_1);
  });

  it('contrôle authentification, rôle, assignation et isolation entre fermes et entreprises', async () => {
    const { app } = await buildLocalApp();
    const path = reportPath(FARM_HT, TASK_HT_ASSIGNED);

    // 401 sans identité.
    const unauth = await call(app, path, {
      method: 'POST',
      headers: { 'idempotency-key': 'k-unauth' },
      body: validPayload(),
    });
    expect(unauth.status).toBe(401);

    // 403 : responsable de la ferme ou autre membre sur la même ferme, non assigné à la tâche.
    const byManager = await call(app, path, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'k-manager' },
      body: validPayload(),
    });
    expect(byManager.status).toBe(403);

    const byMember = await call(app, path, {
      method: 'POST',
      userId: MEMBER_A,
      headers: { 'idempotency-key': 'k-member' },
      body: validPayload(),
    });
    expect(byMember.status).toBe(403);

    // 404 uniforme : employée d'une autre ferme (Côte Est), affectation révoquée, ou autre entreprise.
    const byOtherFarmEmployee = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_CE,
      headers: { 'idempotency-key': 'k-other-farm' },
      body: validPayload(),
    });
    expect(byOtherFarmEmployee.status).toBe(404);

    const byOtherOrg = await call(app, path, {
      method: 'POST',
      userId: ADMIN_B,
      headers: { 'idempotency-key': 'k-other-org' },
      body: validPayload(),
    });
    expect(byOtherOrg.status).toBe(404);

    // L'employé assigné soumet son rapport.
    const created = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'k-ok' },
      body: validPayload(),
    });
    expect(created.status).toBe(201);

    // Lecture GET : autorisée au responsable de la ferme et à l'assigné, 403 à un autre membre de la ferme, 404 hors ferme.
    const readByManager = await call(app, path, { userId: MANAGER_HT_CE });
    expect(readByManager.status).toBe(200);
    expect(body<{ items: unknown[] }>(readByManager).items).toHaveLength(1);

    const readByAssignee = await call(app, path, { userId: EMPLOYEE_HT });
    expect(readByAssignee.status).toBe(200);
    expect(body<{ items: unknown[] }>(readByAssignee).items).toHaveLength(1);

    const readByOtherMemberSameFarm = await call(app, path, { userId: MEMBER_A });
    expect(readByOtherMemberSameFarm.status).toBe(403);

    const readByOtherFarmEmployee = await call(app, path, { userId: EMPLOYEE_CE });
    expect(readByOtherFarmEmployee.status).toBe(404);

    const readRevokedFarm = await call(app, reportPath(FARM_CE, TASK_HT_ASSIGNED), { userId: EMPLOYEE_HT });
    expect(readRevokedFarm.status).toBe(404);
  });

  it('valide les entrées, la clé d’idempotence et refuse les tâches terminées ou annulées', async () => {
    const { app } = await buildLocalApp({
      mutate: (data) => ({
        ...data,
        tasks: data.tasks.map((t) => (t.id === TASK_HT_IN_PROGRESS ? { ...t, status: 'done' as const } : t)),
      }),
    });

    const openPath = reportPath(FARM_HT, TASK_HT_ASSIGNED);
    const donePath = reportPath(FARM_HT, TASK_HT_IN_PROGRESS);

    // Idempotency-Key manquante.
    expect(
      (await call(app, openPath, { method: 'POST', userId: EMPLOYEE_HT, body: validPayload() })).status,
    ).toBe(400);

    // Corps vide (ni commentaire ni photo).
    expect(
      (
        await call(app, openPath, {
          method: 'POST',
          userId: EMPLOYEE_HT,
          headers: { 'idempotency-key': 'k-empty' },
          body: { comment: '   ', photos: [] },
        })
      ).status,
    ).toBe(400);

    // MIME non autorisé, taille > 10 Mo, traversée de chemin, photo en double.
    for (const badPhotos of [
      [{ id: PHOTO_ID_1, fileName: 'doc.pdf', mimeType: 'application/pdf', sizeBytes: 100 }],
      [{ id: PHOTO_ID_1, fileName: 'gros.jpg', mimeType: 'image/jpeg', sizeBytes: 10 * 1024 * 1024 + 1 }],
      [{ id: PHOTO_ID_1, fileName: '../secret.png', mimeType: 'image/png', sizeBytes: 68 }],
      [
        { id: PHOTO_ID_1, fileName: 'a.png', mimeType: 'image/png', sizeBytes: 68 },
        { id: PHOTO_ID_1, fileName: 'b.png', mimeType: 'image/png', sizeBytes: 68 },
      ],
      [
        { id: PHOTO_ID_1, fileName: '1.png', mimeType: 'image/png', sizeBytes: 68 },
        { id: PHOTO_ID_2, fileName: '2.png', mimeType: 'image/png', sizeBytes: 68 },
        {
          id: '00000000-0000-4000-8000-000000009003',
          fileName: '3.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
        {
          id: '00000000-0000-4000-8000-000000009004',
          fileName: '4.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
        {
          id: '00000000-0000-4000-8000-000000009005',
          fileName: '5.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
        {
          id: '00000000-0000-4000-8000-000000009006',
          fileName: '6.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
      ],
    ]) {
      const res = await call(app, openPath, {
        method: 'POST',
        userId: EMPLOYEE_HT,
        headers: { 'idempotency-key': 'k-bad-photo' },
        body: validPayload({ photos: badPhotos }),
      });
      expect(res.status).toBe(400);
    }

    // Tâche déjà terminée : 422 BUSINESS_RULE_VIOLATION.
    const onDone = await call(app, donePath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'k-done' },
      body: validPayload(),
    });
    expect(onDone.status).toBe(422);
    expect(body(onDone).code).toBe('BUSINESS_RULE_VIOLATION');
  });

  it('refuse le replay (403) après réassignation de la tâche dans l’adaptateur mémoire et propage 500 sur erreur transitoire', async () => {
    const data = await loadFixtures();
    const mutableTasks = data.tasks.map((t) => ({ ...t }));
    const memoryReports = createMemoryTaskReportsRepository(mutableTasks);
    const baseRepos = createFixtureRepositories(data);
    const app = createApp({
      mode: 'local',
      repositories: {
        ...baseRepos,
        tasks: {
          async listTasks(organizationId, farmId) {
            return mutableTasks.filter((t) => t.organizationId === organizationId && t.farmId === farmId);
          },
        },
        taskReports: memoryReports,
      },
      weather: demoWeatherProvider(data.weatherDemo),
      logger: { log() {} },
      now: () => FIXED_NOW,
    });

    const path = reportPath(FARM_HT, TASK_HT_ASSIGNED);
    const first = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'k-reassign' },
      body: validPayload(),
    });
    expect(first.status).toBe(201);

    // Réassignation de la tâche à un autre utilisateur.
    const idx = mutableTasks.findIndex((t) => t.id === TASK_HT_ASSIGNED);
    const currentTask = mutableTasks[idx];
    if (!currentTask) throw new Error('Tâche introuvable dans les fixtures.');
    mutableTasks[idx] = { ...currentTask, assigneeUserId: MANAGER_HT_CE };

    // L'ancien assigné reçoit 403 FORBIDDEN au lieu d'un replay 200.
    const replayAfterReassign = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'k-reassign' },
      body: validPayload(),
    });
    expect(replayAfterReassign.status).toBe(403);
    expect(body(replayAfterReassign).code).toBe('FORBIDDEN');

    // Une erreur fournisseur transitoire propagée par le dépôt renvoie 500 (rejouable), jamais 409.
    const transientApp = createApp({
      mode: 'local',
      repositories: {
        ...baseRepos,
        taskReports: {
          findReportByTask: async () => null,
          submitReport: async () => {
            throw Object.assign(new Error('TransactionConflict'), {
              name: 'TransactionCanceledException',
            });
          },
          confirmPhotoUpload: async () => {
            throw new Error('Non utilisé dans ce test.');
          },
        },
      },
      weather: demoWeatherProvider(data.weatherDemo),
      logger: { log() {} },
      now: () => FIXED_NOW,
    });
    const transientRes = await call(transientApp, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'k-transient' },
      body: validPayload(),
    });
    expect(transientRes.status).toBe(500);
    expect(body(transientRes).code).toBe('INTERNAL_ERROR');
  });
});

describe('serveur local HTTP : POST et reprise idempotente bout en bout', () => {
  let server: Server;
  let baseUrl: string;

  beforeAll(async () => {
    const { app } = await buildLocalApp();
    const listener = createLocalRequestListener(app);
    server = createServer((req, res) => void listener(req, res));
    await new Promise<void>((resolve) => server.listen(0, '127.0.0.1', resolve));
    baseUrl = `http://127.0.0.1:${(server.address() as AddressInfo).port}`;
  });

  afterAll(async () => {
    await new Promise<void>((resolve) => server.close(() => resolve()));
  });

  it('reçoit POST JSON avec Idempotency-Key, rejette JSON mal formé et rejoue sans doublon', async () => {
    const url = `${baseUrl}${reportPath(FARM_HT, TASK_HT_ASSIGNED)}`;

    const badJson = await fetch(url, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'http-bad-json',
      },
      body: '{invalide',
    });
    expect(badJson.status).toBe(400);

    // Corps dépassant MAX_JSON_BODY_BYTES (64 Kio) : renvoie une réponse JSON 400 fiable sans casser la connexion.
    const oversized = await fetch(url, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'http-oversized',
      },
      body: JSON.stringify({ comment: 'a'.repeat(70 * 1024), photos: [] }),
    });
    expect(oversized.status).toBe(400);
    const oversizedJson = (await oversized.json()) as {
      code: string;
      fieldErrors?: { body?: string[] };
      requestId: string;
    };
    expect(oversizedJson.code).toBe('VALIDATION_FAILED');
    expect(oversizedJson.fieldErrors?.body).toBeDefined();
    expect(oversizedJson.requestId).toBeTruthy();

    const first = await fetch(url, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'http-retry-key-1',
      },
      body: JSON.stringify(validPayload()),
    });
    expect(first.status).toBe(201);
    const firstJson = (await first.json()) as { id: string };

    const second = await fetch(url, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'http-retry-key-1',
      },
      body: JSON.stringify(validPayload()),
    });
    expect(second.status).toBe(200);
    expect((await second.json()) as { id: string }).toEqual(firstJson);

    const managerRead = await fetch(url, {
      headers: { [LOCAL_USER_HEADER]: ADMIN_A },
    });
    expect(managerRead.status).toBe(200);
    const list = (await managerRead.json()) as { items: Array<{ id: string }> };
    expect(list.items).toHaveLength(1);
    expect(list.items[0]?.id).toBe(firstJson.id);
  });

  it('traite proprement une requête interrompue pendant la lecture du corps sans rejet non géré et reste utilisable', async () => {
    const unhandledRejections: unknown[] = [];
    const onUnhandledRejection = (reason: unknown) => {
      unhandledRejections.push(reason);
    };
    process.on('unhandledRejection', onUnhandledRejection);

    try {
      const port = (server.address() as AddressInfo).port;
      await new Promise<void>((resolve) => {
        const clientReq = httpRequest({
          host: '127.0.0.1',
          port,
          method: 'POST',
          path: reportPath(FARM_HT, TASK_HT_ASSIGNED),
          headers: {
            [LOCAL_USER_HEADER]: EMPLOYEE_HT,
            'content-type': 'application/json',
            'idempotency-key': 'http-aborted-body',
            'content-length': '200',
          },
        });
        clientReq.on('error', () => {
          // Erreur attendue côté client après destruction volontaire de la socket.
        });
        clientReq.on('close', () => resolve());
        clientReq.write('{"comment":"corps interrompu');
        setTimeout(() => {
          clientReq.destroy();
        }, 20);
      });

      // Laisse le temps aux callbacks réseau/microtâches de se terminer.
      await new Promise((resolve) => setTimeout(resolve, 30));
      expect(unhandledRejections).toEqual([]);

      // Le serveur loopback reste parfaitement utilisable pour les requêtes suivantes.
      const health = await fetch(`${baseUrl}/v1/health`);
      expect(health.status).toBe(200);
    } finally {
      process.off('unhandledRejection', onUnhandledRejection);
    }
  });
});
