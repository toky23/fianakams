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
          reviewReport: async () => {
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

describe('validation et demande de correction motivée par le responsable autorisé', () => {
  it('bloque la validation tant que des photos sont en attente, puis valide atomiquement quand elles sont prêtes', async () => {
    const { app, memoryAttachments } = await buildLocalApp();
    const taskId = '00000000-0000-4000-8000-000000000801';
    const photoId = '00000000-0000-4000-8000-000000009701';
    const reportPath = farmPath(FARM_HT, `tasks/${taskId}/reports`);

    const pngBytes = Buffer.alloc(68);
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(pngBytes, 0);

    // 1. L'employé soumet un compte rendu avec 1 photo encore pending_upload.
    const submitted = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'review-validate-1' },
      body: {
        comment: 'Collecte réalisée sur le bâtiment A.',
        quantityNote: '48 œufs',
        photos: [
          {
            id: photoId,
            fileName: 'collecte-fictive.png',
            mimeType: 'image/png',
            sizeBytes: pngBytes.length,
          },
        ],
      },
    });
    expect(submitted.status).toBe(201);
    expect(body(submitted).reviewedByUserId).toBeNull();
    expect(body(submitted).reviewedAt).toBeNull();
    expect(body(submitted).reviewNote).toBeNull();

    // 2. Aucun accès employé en écriture de décision (403 FORBIDDEN).
    const employeeAttempt = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      body: { decision: 'validated' },
    });
    expect(employeeAttempt.status).toBe(403);
    expect(body(employeeAttempt).code).toBe('FORBIDDEN');

    // 3. Cloisonnement ferme/organisation : un responsable d'une autre ferme/entreprise reçoit 404 uniforme.
    const otherOrgAttempt = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: ADMIN_B,
      body: { decision: 'validated' },
    });
    expect(otherOrgAttempt.status).toBe(404);
    expect(body(otherOrgAttempt).code).toBe('NOT_FOUND');

    // 4. Pas de validation quand des photos sont encore en attente (422 BUSINESS_RULE_VIOLATION).
    const blockedValidation = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'validated', reviewNote: 'Tentative trop tôt' },
    });
    expect(blockedValidation.status).toBe(422);
    expect(body(blockedValidation).code).toBe('BUSINESS_RULE_VIOLATION');

    // 5. Confirmation de la photo puis validation par le responsable autorisé.
    const firstPhoto = (body(submitted).photos as Array<{ storageKey: string }>)[0];
    if (!firstPhoto) {
      throw new Error('Photo attendue dans le rapport soumis');
    }
    const storageKey = firstPhoto.storageKey;
    memoryAttachments.putRawObject(storageKey, pngBytes, 'image/png');
    const confirmed = await call(app, `${reportPath}/attachments/${photoId}/confirm`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(confirmed.status).toBe(200);

    const validated = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'validated', reviewNote: 'Quantité et photo vérifiées.' },
    });
    expect(validated.status).toBe(200);
    expect(body(validated).validationStatus).toBe('validated');
    expect(body(validated).reviewedByUserId).toBe(MANAGER_HT_CE);
    expect(body(validated).reviewedAt).toBe(FIXED_NOW.toISOString());
    expect(body(validated).reviewNote).toBe('Quantité et photo vérifiées.');

    // La tâche est passée atomiquement à `done`.
    const tasksAfter = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const updatedTask = (body(tasksAfter).items as Array<{ id: string; status: string }>).find(
      (t) => t.id === taskId,
    );
    expect(updatedTask?.status).toBe('done');

    // 6. Toute décision ultérieure renvoie 409 CONFLICT.
    const secondDecision = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: ADMIN_A,
      body: { decision: 'rejected', reviewNote: 'Trop tard' },
    });
    expect(secondDecision.status).toBe(409);
    expect(body(secondDecision).code).toBe('CONFLICT');

    // 7. Impossible d'uploader/confirmer sur un compte rendu déjà examiné (409 CONFLICT).
    const uploadAfterReview = await call(app, `${reportPath}/attachments/${photoId}/upload-url`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(uploadAfterReview.status).toBe(409);
  });

  it('demande une correction motivée (motif obligatoire, tâche -> in_progress) et résiste aux décisions concurrentes', async () => {
    const { app } = await buildLocalApp();
    const taskId = '00000000-0000-4000-8000-000000000801';
    const reportPath = farmPath(FARM_HT, `tasks/${taskId}/reports`);

    const submitted = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'review-reject-1' },
      body: { comment: 'Nettoyage partiel.', photos: [] },
    });
    expect(submitted.status).toBe(201);

    // Motif vide ou blanc refusé en 400 VALIDATION_FAILED.
    const missingNote = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'rejected', reviewNote: '   ' },
    });
    expect(missingNote.status).toBe(400);
    expect(body(missingNote).code).toBe('VALIDATION_FAILED');

    // Décisions concurrentes : exactement une gagne (200), l'autre reçoit 409 CONFLICT.
    const [resA, resB] = await Promise.all([
      call(app, `${reportPath}/review`, {
        method: 'POST',
        userId: MANAGER_HT_CE,
        body: { decision: 'rejected', reviewNote: 'Préciser le lot et la quantité réelle.' },
      }),
      call(app, `${reportPath}/review`, {
        method: 'POST',
        userId: ADMIN_A,
        body: { decision: 'validated', reviewNote: 'Validé' },
      }),
    ]);
    expect([resA.status, resB.status].sort()).toEqual([200, 409]);

    const winner = resA.status === 200 ? resA : resB;
    const expectedTaskStatus = body(winner).validationStatus === 'validated' ? 'done' : 'in_progress';
    const tasksAfter = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const updatedTask = (body(tasksAfter).items as Array<{ id: string; status: string }>).find(
      (t) => t.id === taskId,
    );
    expect(updatedTask?.status).toBe(expectedTaskStatus);
  });

  it('parcours rejet -> correction -> renvoi versionné (idempotent, historique immuable) -> validation ciblée sur la révision courante', async () => {
    const { app, memoryAttachments } = await buildLocalApp();
    const taskId = '00000000-0000-4000-8000-000000000801';
    const reportPath = farmPath(FARM_HT, `tasks/${taskId}/reports`);
    const photoRev1Id = '00000000-0000-4000-8000-000000009911';
    const photoRev2Id = '00000000-0000-4000-8000-000000009922';
    const pngBytes = Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d]);

    // 1. Soumission révision 1 avec 1 photo confirmée.
    const rev1 = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev1-submit' },
      body: {
        comment: 'Nettoyage initial du bâtiment A.',
        quantityNote: '2 sacs',
        photos: [
          {
            id: photoRev1Id,
            fileName: 'rev1-photo.png',
            mimeType: 'image/png',
            sizeBytes: pngBytes.length,
          },
        ],
      },
    });
    expect(rev1.status).toBe(201);
    expect(body(rev1).revision).toBe(1);
    expect(body(rev1).previousRevisions).toEqual([]);

    const rev1Photos = body(rev1).photos as Array<{ id: string; storageKey: string }>;
    const rev1StorageKey = rev1Photos[0]?.storageKey;
    if (!rev1StorageKey) throw new Error('Clé photo rev 1 attendue');
    memoryAttachments.putRawObject(rev1StorageKey, pngBytes, 'image/png');
    const confirmRev1 = await call(app, `${reportPath}/attachments/${photoRev1Id}/confirm`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(confirmRev1.status).toBe(200);

    // 2. Le responsable demande une correction motivée sur la révision 1.
    const rejected = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: {
        decision: 'rejected',
        reviewNote: 'Préciser le lot traité et ajouter une photo du sol propre.',
        revision: 1,
      },
    });
    expect(rejected.status).toBe(200);
    expect(body(rejected).validationStatus).toBe('rejected');
    expect(body(rejected).revision).toBe(1);

    // 3. Garde-fous droits & intégrité avant renvoi.
    // 3a. Sans `previousRevision`, impossible de contourner la règle (409 CONFLICT).
    const withoutPrevRev = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-missing-prev' },
      body: { comment: 'Tentative sans previousRevision', photos: [] },
    });
    expect(withoutPrevRev.status).toBe(409);

    // 3b. Révision obsolète / erronée refusée en 409 CONFLICT.
    const wrongPrevRev = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-wrong-prev' },
      body: { comment: 'Tentative mauvaise révision', previousRevision: 2, photos: [] },
    });
    expect(wrongPrevRev.status).toBe(409);

    // 3c. Autre employé ou responsable interdit de renvoyer (403) et hors ferme/org (404).
    const otherEmployeeResubmit = await call(app, reportPath, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      headers: { 'idempotency-key': 'rev2-by-manager' },
      body: { comment: 'Tentative par le responsable', previousRevision: 1, photos: [] },
    });
    expect(otherEmployeeResubmit.status).toBe(403);

    const otherOrgResubmit = await call(app, reportPath, {
      method: 'POST',
      userId: ADMIN_B,
      headers: { 'idempotency-key': 'rev2-other-org' },
      body: { comment: 'Hors organisation', previousRevision: 1, photos: [] },
    });
    expect(otherOrgResubmit.status).toBe(404);

    // 3d. Réutilisation d'un identifiant de photo de la révision 1 refusée (400).
    const reusedPhotoId = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-reused-photo' },
      body: {
        comment: 'Correction avec photo réutilisée',
        previousRevision: 1,
        photos: [
          {
            id: photoRev1Id,
            fileName: 'rev2-dup.png',
            mimeType: 'image/png',
            sizeBytes: pngBytes.length,
          },
        ],
      },
    });
    expect(reusedPhotoId.status).toBe(400);

    // 4. Renvoi légitime de la révision 2 par l'employé assigné + rejeu idempotent.
    const rev2Body = {
      comment: 'Bâtiment A lot 3 nettoyé, sol sec et contrôlé.',
      quantityNote: '3 sacs',
      previousRevision: 1,
      photos: [
        {
          id: photoRev2Id,
          fileName: 'rev2-sol-propre.png',
          mimeType: 'image/png',
          sizeBytes: pngBytes.length,
        },
      ],
    };
    const rev2 = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-submit' },
      body: rev2Body,
    });
    expect(rev2.status).toBe(201);
    expect(body(rev2).revision).toBe(2);
    expect(body(rev2).validationStatus).toBe('submitted');
    expect(body(rev2).reviewedByUserId).toBeNull();
    expect(body(rev2).reviewNote).toBeNull();

    // L'historique immuable contient exactement la révision 1 (décision, motif, pièces).
    const history = body(rev2).previousRevisions as Array<Record<string, unknown>>;
    expect(history).toHaveLength(1);
    expect(history[0]?.revision).toBe(1);
    expect(history[0]?.comment).toBe('Nettoyage initial du bâtiment A.');
    expect(history[0]?.validationStatus).toBe('rejected');
    expect(history[0]?.reviewedByUserId).toBe(MANAGER_HT_CE);
    expect(history[0]?.reviewNote).toBe('Préciser le lot traité et ajouter une photo du sol propre.');
    const archivedPhotos = history[0]?.photos as Array<{ id: string; status: string; storageKey: string }>;
    expect(archivedPhotos).toHaveLength(1);
    expect(archivedPhotos[0]?.id).toBe(photoRev1Id);
    expect(archivedPhotos[0]?.status).toBe('ready');
    expect(archivedPhotos[0]?.storageKey).toBe(rev1StorageKey);

    // Rejeu idempotent avec la même clé -> 200 et même révision 2 sans doublon.
    const rev2Replay = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-submit' },
      body: rev2Body,
    });
    expect(rev2Replay.status).toBe(200);
    expect(body(rev2Replay).id).toBe(body(rev2).id);
    expect(body(rev2Replay).revision).toBe(2);

    // Clé réutilisée avec autre contenu -> 409 CONFLICT.
    const rev2ConflictKey = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'rev2-submit' },
      body: { ...rev2Body, comment: 'Contenu différent' },
    });
    expect(rev2ConflictKey.status).toBe(409);

    // Les pièces jointes de la révision 1 archivée ne peuvent plus être modifiées/confirmées (404).
    const touchArchivedPhoto = await call(app, `${reportPath}/attachments/${photoRev1Id}/confirm`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(touchArchivedPhoto.status).toBe(404);

    // 5. Confirmation de la photo de la révision 2 (clé isolée sous revisions/2/).
    const rev2Photos = body(rev2).photos as Array<{ id: string; storageKey: string }>;
    const rev2StorageKey = rev2Photos[0]?.storageKey;
    if (!rev2StorageKey) throw new Error('Clé photo rev 2 attendue');
    expect(rev2StorageKey).toContain('/revisions/2/attachments/');
    memoryAttachments.putRawObject(rev2StorageKey, pngBytes, 'image/png');
    const confirmRev2 = await call(app, `${reportPath}/attachments/${photoRev2Id}/confirm`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(confirmRev2.status).toBe(200);

    // 5b. Consultation privée de la photo de la révision courante (2) : autorisée pour revision=2,
    //     refusée en 409 pour revision=1 (obsolète), 400 pour revision invalide, et 404 pour la photo archivée de rev 1.
    const downloadRev2Ok = await call(app, `${reportPath}/attachments/${photoRev2Id}/download-url`, {
      userId: MANAGER_HT_CE,
      query: { revision: '2' },
    });
    expect(downloadRev2Ok.status).toBe(200);

    const downloadStaleRev = await call(app, `${reportPath}/attachments/${photoRev2Id}/download-url`, {
      userId: MANAGER_HT_CE,
      query: { revision: '1' },
    });
    expect(downloadStaleRev.status).toBe(409);

    const downloadInvalidRev = await call(app, `${reportPath}/attachments/${photoRev2Id}/download-url`, {
      userId: MANAGER_HT_CE,
      query: { revision: 'abc' },
    });
    expect(downloadInvalidRev.status).toBe(400);

    const downloadArchivedPhoto = await call(app, `${reportPath}/attachments/${photoRev1Id}/download-url`, {
      userId: MANAGER_HT_CE,
      query: { revision: '2' },
    });
    expect(downloadArchivedPhoto.status).toBe(404);

    // Ancien vrai identifiant (rev 1) demandé avec la révision obsolète (revision=1) :
    // la révision du rapport autorisé est vérifiée AVANT la recherche de photoId -> 409 CONFLICT
    // (déclenche le rafraîchissement côté client), alors que sans revision -> 404.
    const downloadArchivedPhotoWithStaleRev = await call(
      app,
      `${reportPath}/attachments/${photoRev1Id}/download-url`,
      {
        userId: MANAGER_HT_CE,
        query: { revision: '1' },
      },
    );
    expect(downloadArchivedPhotoWithStaleRev.status).toBe(409);

    const downloadArchivedPhotoWithoutRev = await call(
      app,
      `${reportPath}/attachments/${photoRev1Id}/download-url`,
      {
        userId: MANAGER_HT_CE,
      },
    );
    expect(downloadArchivedPhotoWithoutRev.status).toBe(404);

    // 6. Validation ciblée : une décision sur révision obsolète (revision: 1) ou sans champ `revision`
    //    (qui cible uniquement v1) renvoie 409 CONFLICT sur la révision 2.
    const staleReview = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'validated', reviewNote: 'Obsolète', revision: 1 },
    });
    expect(staleReview.status).toBe(409);

    const legacyClientReviewWithoutRevision = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'validated', reviewNote: 'Ancien client sans champ revision' },
    });
    expect(legacyClientReviewWithoutRevision.status).toBe(409);

    // Validation ciblée sur la révision courante (revision: 2) -> 200, tâche -> done, historique intact.
    const validatedRev2 = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'validated', reviewNote: 'Correction complète et conforme.', revision: 2 },
    });
    expect(validatedRev2.status).toBe(200);
    expect(body(validatedRev2).revision).toBe(2);
    expect(body(validatedRev2).validationStatus).toBe('validated');
    expect(body(validatedRev2).previousRevisions).toHaveLength(1);

    const tasksFinal = await call(app, farmPath(FARM_HT, 'tasks'), { userId: MANAGER_HT_CE });
    const finalTask = (body(tasksFinal).items as Array<{ id: string; status: string }>).find(
      (t) => t.id === taskId,
    );
    expect(finalTask?.status).toBe('done');
  });

  it('applique la limite métier de 10 révisions (422 BUSINESS_RULE_VIOLATION à la 11e) de façon cohérente avec DynamoDB', async () => {
    const { app } = await buildLocalApp();
    const taskId = '00000000-0000-4000-8000-000000000801';
    const reportPath = farmPath(FARM_HT, `tasks/${taskId}/reports`);

    const first = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'max-rev-1' },
      body: { comment: 'Révision 1', photos: [] },
    });
    expect(first.status).toBe(201);

    for (let rev = 1; rev < 10; rev += 1) {
      const rej = await call(app, `${reportPath}/review`, {
        method: 'POST',
        userId: MANAGER_HT_CE,
        body: { decision: 'rejected', reviewNote: `Retour ${rev}`, revision: rev },
      });
      expect(rej.status).toBe(200);

      const next = await call(app, reportPath, {
        method: 'POST',
        userId: EMPLOYEE_HT,
        headers: { 'idempotency-key': `max-rev-${rev + 1}` },
        body: { comment: `Révision ${rev + 1}`, previousRevision: rev, photos: [] },
      });
      expect(next.status).toBe(201);
      expect(body(next).revision).toBe(rev + 1);
    }

    const rej10 = await call(app, `${reportPath}/review`, {
      method: 'POST',
      userId: MANAGER_HT_CE,
      body: { decision: 'rejected', reviewNote: 'Retour 10', revision: 10 },
    });
    expect(rej10.status).toBe(200);

    const rev11 = await call(app, reportPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'max-rev-11' },
      body: { comment: 'Révision 11 refusée', previousRevision: 10, photos: [] },
    });
    expect(rev11.status).toBe(422);
    expect(body(rev11).code).toBe('BUSINESS_RULE_VIOLATION');
  });
});
