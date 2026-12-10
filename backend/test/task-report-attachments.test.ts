import { mkdtemp, readdir, rm } from 'node:fs/promises';
import { createServer, request as httpRequest, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import {
  createLocalPrivateAttachmentStorage,
  type LocalPrivateAttachmentStorage,
} from '../src/adapters/local-storage/private-attachment-storage.js';
import { createLocalRequestListener, LOCAL_USER_HEADER } from '../src/local/listener.js';
import {
  ADMIN_B,
  EMPLOYEE_CE,
  EMPLOYEE_HT,
  FARM_HT,
  FIXED_NOW,
  MANAGER_HT_CE,
  MEMBER_A,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

// Toutes les images et données de ce fichier sont 100 % fictives et générées en mémoire.

/** Vraie image PNG 1x1 valide (68 octets : signature PNG + IHDR + IDAT + IEND). */
const FICTIONAL_PNG_BYTES = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
  'base64',
);

/** Seconde image PNG 1x1 valide (68 octets, contenu différent) pour tester l'immuabilité. */
const FICTIONAL_PNG_ALT_BYTES = Buffer.from(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
  'base64',
);

/** Vraie image JPEG minimale valide (en-tête SOI/APP0 JFIF + marqueur EOI). */
const FICTIONAL_JPEG_BYTES = Buffer.from([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01,
  0x00, 0x00, 0xff, 0xdb, 0x00, 0x05, 0x00, 0x01, 0x01, 0x01, 0xff, 0xd9,
]);

/** Second JPEG minimal valide (même taille, contenu différent) pour tester l'immuabilité. */
const FICTIONAL_JPEG_ALT_BYTES = Buffer.from([
  0xff, 0xd8, 0xff, 0xe0, 0x00, 0x10, 0x4a, 0x46, 0x49, 0x46, 0x00, 0x01, 0x01, 0x00, 0x00, 0x01, 0x00, 0x01,
  0x00, 0x00, 0xff, 0xdb, 0x00, 0x05, 0x00, 0x01, 0x01, 0x02, 0xff, 0xd9,
]);

const TASK_HT_TODO = '00000000-0000-4000-8000-000000000801'; // Ramasser les œufs (EMPLOYEE_HT)
const TASK_HT_IN_PROGRESS = '00000000-0000-4000-8000-000000000802'; // Désherber (EMPLOYEE_HT)
const PHOTO_PNG_ID = '00000000-0000-4000-8000-000000009201';
const PHOTO_JPEG_ID = '00000000-0000-4000-8000-000000009202';
const PHOTO_FAKE_PNG_ID = '00000000-0000-4000-8000-000000009203';

function reportPath(farmId: string, taskId: string): string {
  return farmPath(farmId, `tasks/${taskId}/reports`);
}

function attachmentPath(farmId: string, taskId: string, photoId: string, action: string): string {
  return `${reportPath(farmId, taskId)}/attachments/${photoId}/${action}`;
}

async function listFilesRecursive(dir: string): Promise<string[]> {
  const entries = await readdir(dir, { withFileTypes: true });
  const results: string[] = [];
  for (const entry of entries) {
    const full = path.join(dir, entry.name);
    if (entry.isDirectory()) {
      results.push(...(await listFilesRecursive(full)));
    } else {
      results.push(full);
    }
  }
  return results;
}

describe('transfert binaire privé de photos de compte rendu : intégration bout en bout', () => {
  let storageDir: string;
  let currentNow = new Date(FIXED_NOW.getTime());
  let storage: LocalPrivateAttachmentStorage;
  let apiServer: Server;
  let apiBaseUrl: string;

  beforeAll(async () => {
    storageDir = await mkdtemp(path.join(tmpdir(), 'fianakams-attachments-test-'));
    storage = await createLocalPrivateAttachmentStorage({
      rootDir: storageDir,
      now: () => currentNow,
    });
    const { app } = await buildLocalApp({ attachments: storage });
    const listener = createLocalRequestListener(app);
    apiServer = createServer((req, res) => void listener(req, res));
    await new Promise<void>((resolve) => apiServer.listen(0, '127.0.0.1', resolve));
    apiBaseUrl = `http://127.0.0.1:${(apiServer.address() as AddressInfo).port}`;
  });

  afterAll(async () => {
    await new Promise<void>((resolve) => apiServer.close(() => resolve()));
    await storage.close();
    await rm(storageDir, { recursive: true, force: true });
  });

  it('transfère un vrai PNG fictif, survit à une interruption réseau sans doublon, confirme puis relit avec contrôle des droits', async () => {
    currentNow = new Date(FIXED_NOW.getTime());
    const rPath = reportPath(FARM_HT, TASK_HT_TODO);

    // 1. Soumission du compte rendu : photo créée en état pending_upload.
    const submitRes = await fetch(`${apiBaseUrl}${rPath}`, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'e2e-png-transfer-1',
      },
      body: JSON.stringify({
        comment: 'Photo de contrôle de la collecte.',
        quantityNote: '36 œufs',
        photos: [
          {
            id: PHOTO_PNG_ID,
            fileName: 'collecte-fictive.png',
            mimeType: 'image/png',
            sizeBytes: FICTIONAL_PNG_BYTES.length,
          },
        ],
      }),
    });
    expect(submitRes.status).toBe(201);
    const createdReport = (await submitRes.json()) as {
      photos: Array<{ id: string; storageKey: string; status: string }>;
    };
    expect(createdReport.photos).toHaveLength(1);
    const createdPhoto = createdReport.photos[0];
    if (!createdPhoto) throw new Error('Photo absente de la réponse.');
    expect(createdPhoto.status).toBe('pending_upload');
    const storageKey = createdPhoto.storageKey;

    // 2. Avant transfert : confirm échoue (422) et download-url échoue (409).
    const confirmBeforeUpload = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmBeforeUpload.status).toBe(422);

    const downloadBeforeConfirm = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'download-url')}`,
      { headers: { [LOCAL_USER_HEADER]: MANAGER_HT_CE } },
    );
    expect(downloadBeforeConfirm.status).toBe(409);

    // 3. Demande du lien signé PUT par la personne assignée.
    const uploadGrantRes1 = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'upload-url')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(uploadGrantRes1.status).toBe(200);
    const grant1 = (await uploadGrantRes1.json()) as {
      photo: { status: string };
      upload: { method: string; url: string; headers: Record<string, string>; expiresAt: string } | null;
    };
    expect(grant1.photo.status).toBe('pending_upload');
    const upload1 = grant1.upload;
    if (!upload1) throw new Error('Lien upload-url attendu.');
    expect(upload1.method).toBe('PUT');
    expect(upload1.headers['content-type']).toBe('image/png');
    expect(upload1.headers['content-length']).toBe(String(FICTIONAL_PNG_BYTES.length));

    // 4. Interruption réseau volontaire en plein transfert PUT : aucun fichier partiel publié, aucun rejet non géré.
    const unhandledRejections: unknown[] = [];
    const onUnhandled = (reason: unknown) => unhandledRejections.push(reason);
    process.on('unhandledRejection', onUnhandled);
    try {
      const uploadUrl = new URL(upload1.url);
      await new Promise<void>((resolve) => {
        const req = httpRequest({
          host: uploadUrl.hostname,
          port: Number(uploadUrl.port),
          method: 'PUT',
          path: `${uploadUrl.pathname}${uploadUrl.search}`,
          headers: upload1.headers,
        });
        req.on('error', () => {
          // Erreur attendue côté client après destruction de la socket.
        });
        req.on('close', () => resolve());
        req.write(FICTIONAL_PNG_BYTES.subarray(0, 20));
        setTimeout(() => req.destroy(), 20);
      });
      await new Promise((resolve) => setTimeout(resolve, 40));
      expect(unhandledRejections).toEqual([]);
    } finally {
      process.off('unhandledRejection', onUnhandled);
    }

    // Aucun fichier partiel ni fichier temporaire laissé dans le stockage isolé.
    expect(await listFilesRecursive(storageDir)).toEqual([]);
    const confirmAfterAbort = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmAfterAbort.status).toBe(422);

    // 5. Reprise après interruption : nouveau lien signé PUT sur la même clé, puis transfert complet des octets réels.
    const uploadGrantRes2 = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'upload-url')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(uploadGrantRes2.status).toBe(200);
    const grant2 = (await uploadGrantRes2.json()) as {
      upload: { url: string; headers: Record<string, string> };
    };

    const putRes = await fetch(grant2.upload.url, {
      method: 'PUT',
      headers: grant2.upload.headers,
      body: FICTIONAL_PNG_BYTES,
    });
    expect(putRes.status).toBe(200);

    // 5b. Immuabilité dès la première publication complète valide (même tant que l'autorisation reste valide) :
    // - répétition strictement identique -> 200 sans modifier le contenu ;
    // - contenu différent (même taille, même MIME PNG) -> 409 CONFLICT, fichier original intact.
    expect(FICTIONAL_PNG_ALT_BYTES.length).toBe(FICTIONAL_PNG_BYTES.length);
    const putIdenticalAgain = await fetch(grant2.upload.url, {
      method: 'PUT',
      headers: grant2.upload.headers,
      body: FICTIONAL_PNG_BYTES,
    });
    expect(putIdenticalAgain.status).toBe(200);

    const putDifferentContent = await fetch(grant2.upload.url, {
      method: 'PUT',
      headers: grant2.upload.headers,
      body: FICTIONAL_PNG_ALT_BYTES,
    });
    expect(putDifferentContent.status).toBe(409);

    // 6. Confirmation : vérifie taille + Content-Type + magic bytes PNG et passe la photo à ready.
    const confirmRes = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmRes.status).toBe(200);
    const confirmedPhoto = (await confirmRes.json()) as { id: string; status: string };
    expect(confirmedPhoto.id).toBe(PHOTO_PNG_ID);
    expect(confirmedPhoto.status).toBe('ready');

    // 7. Reprise idempotente après confirmation : aucun doublon créé.
    const confirmAgain = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmAgain.status).toBe(200);
    expect(await confirmAgain.json()).toEqual(confirmedPhoto);

    const uploadAfterReady = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'upload-url')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(uploadAfterReady.status).toBe(200);
    const uploadAfterReadyBody = (await uploadAfterReady.json()) as {
      photo: { status: string };
      upload: unknown;
    };
    expect(uploadAfterReadyBody.photo.status).toBe('ready');
    expect(uploadAfterReadyBody.upload).toBeNull();

    // Exactement 1 fichier binaire + 1 fichier métadonnées sur le disque isolé, aucun .tmp résiduel.
    const storedFiles = await listFilesRecursive(storageDir);
    expect(storedFiles.filter((f) => f.includes('.tmp-'))).toEqual([]);
    expect(storedFiles.filter((f) => !f.endsWith('.meta.json'))).toHaveLength(1);

    // 8. Relecture privée par le responsable de ferme (MANAGER_HT_CE) et par l'assigné (EMPLOYEE_HT).
    for (const readerId of [MANAGER_HT_CE, EMPLOYEE_HT]) {
      const downloadGrantRes = await fetch(
        `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'download-url')}`,
        { headers: { [LOCAL_USER_HEADER]: readerId } },
      );
      expect(downloadGrantRes.status).toBe(200);
      const downloadGrant = (await downloadGrantRes.json()) as {
        photo: { status: string; storageKey: string };
        download: { method: string; url: string };
      };
      expect(downloadGrant.photo.status).toBe('ready');
      expect(downloadGrant.download.method).toBe('GET');

      const binaryRes = await fetch(downloadGrant.download.url);
      expect(binaryRes.status).toBe(200);
      expect(binaryRes.headers.get('content-type')).toBe('image/png');
      expect(binaryRes.headers.get('cache-control')).toBe('private, no-store');
      expect(binaryRes.headers.get('x-content-type-options')).toBe('nosniff');
      const downloadedBytes = Buffer.from(await binaryRes.arrayBuffer());
      expect(Buffer.compare(downloadedBytes, FICTIONAL_PNG_BYTES)).toBe(0);
    }

    // 9. Accès direct au stockage privé sans signature ou avec signature falsifiée : 403 FORBIDDEN.
    const directNoSig = await fetch(`${storage.baseUrl}/objects/${storageKey}`);
    expect(directNoSig.status).toBe(403);
    const directBadSig = await fetch(
      `${storage.baseUrl}/objects/${storageKey}?exp=${currentNow.getTime() + 60_000}&ct=image/png&fn=collecte-fictive.png&sig=${'0'.repeat(64)}`,
    );
    expect(directBadSig.status).toBe(403);

    // 10. Contrôle strict des droits sur toutes les routes.
    // Anonyme -> 401
    expect(
      (await fetch(`${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'download-url')}`))
        .status,
    ).toBe(401);
    // Responsable de ferme -> 403 sur upload-url et confirm (seul l'assigné peut transférer)
    expect(
      (
        await fetch(`${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'upload-url')}`, {
          method: 'POST',
          headers: { [LOCAL_USER_HEADER]: MANAGER_HT_CE },
        })
      ).status,
    ).toBe(403);
    expect(
      (
        await fetch(`${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm')}`, {
          method: 'POST',
          headers: { [LOCAL_USER_HEADER]: MANAGER_HT_CE },
        })
      ).status,
    ).toBe(403);
    // Autre membre de la même ferme -> 403 sur upload-url, confirm et download-url
    for (const [action, method] of [
      ['upload-url', 'POST'],
      ['confirm', 'POST'],
      ['download-url', 'GET'],
    ] as const) {
      expect(
        (
          await fetch(`${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, action)}`, {
            method,
            headers: { [LOCAL_USER_HEADER]: MEMBER_A },
          })
        ).status,
      ).toBe(403);
    }
    // Autre ferme (EMPLOYEE_CE) et autre entreprise (ADMIN_B) -> 404 uniforme
    for (const outsiderId of [EMPLOYEE_CE, ADMIN_B]) {
      for (const [action, method] of [
        ['upload-url', 'POST'],
        ['confirm', 'POST'],
        ['download-url', 'GET'],
      ] as const) {
        expect(
          (
            await fetch(`${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, action)}`, {
              method,
              headers: { [LOCAL_USER_HEADER]: outsiderId },
            })
          ).status,
        ).toBe(404);
      }
    }
  });

  it('accepte un vrai JPEG fictif immuable, rejette un faux PNG avant publication en permettant la reprise, et rejette les liens expirés', async () => {
    currentNow = new Date(FIXED_NOW.getTime());
    const rPath = reportPath(FARM_HT, TASK_HT_IN_PROGRESS);
    const fakePngSameSize = Buffer.alloc(FICTIONAL_PNG_BYTES.length, 0x41); // 'AAAA...' même taille qu'un PNG

    const submitRes = await fetch(`${apiBaseUrl}${rPath}`, {
      method: 'POST',
      headers: {
        [LOCAL_USER_HEADER]: EMPLOYEE_HT,
        'content-type': 'application/json',
        'idempotency-key': 'e2e-jpeg-and-fake-png',
      },
      body: JSON.stringify({
        comment: 'Test JPEG valide et reprise après faux PNG.',
        photos: [
          {
            id: PHOTO_JPEG_ID,
            fileName: 'parcelle-fictive.jpg',
            mimeType: 'image/jpeg',
            sizeBytes: FICTIONAL_JPEG_BYTES.length,
          },
          {
            id: PHOTO_FAKE_PNG_ID,
            fileName: 'reprise-valide.png',
            mimeType: 'image/png',
            sizeBytes: FICTIONAL_PNG_BYTES.length,
          },
        ],
      }),
    });
    expect(submitRes.status).toBe(201);

    // 1. Vrai JPEG : transfert + immuabilité (409 sur contenu différent) + confirmation + lecture exacte.
    const jpegGrantRes = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_JPEG_ID, 'upload-url')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(jpegGrantRes.status).toBe(200);
    const jpegGrant = (await jpegGrantRes.json()) as {
      upload: { url: string; headers: Record<string, string> };
    };

    // Mauvais Content-Type au PUT -> 403.
    const wrongCtPut = await fetch(jpegGrant.upload.url, {
      method: 'PUT',
      headers: { 'content-type': 'image/png', 'content-length': String(FICTIONAL_JPEG_BYTES.length) },
      body: FICTIONAL_JPEG_BYTES,
    });
    expect(wrongCtPut.status).toBe(403);

    // Mauvaise taille au PUT -> 400.
    const wrongSizePut = await fetch(jpegGrant.upload.url, {
      method: 'PUT',
      headers: { 'content-type': 'image/jpeg', 'content-length': '5' },
      body: FICTIONAL_JPEG_BYTES.subarray(0, 5),
    });
    expect(wrongSizePut.status).toBe(400);

    // Transfert conforme du vrai JPEG.
    const goodJpegPut = await fetch(jpegGrant.upload.url, {
      method: 'PUT',
      headers: jpegGrant.upload.headers,
      body: FICTIONAL_JPEG_BYTES,
    });
    expect(goodJpegPut.status).toBe(200);

    // Tentative de remplacement par un autre JPEG valide de même taille -> 409 CONFLICT.
    const altJpegPut = await fetch(jpegGrant.upload.url, {
      method: 'PUT',
      headers: jpegGrant.upload.headers,
      body: FICTIONAL_JPEG_ALT_BYTES,
    });
    expect(altJpegPut.status).toBe(409);

    const confirmJpeg = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_JPEG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmJpeg.status).toBe(200);

    const jpegDownloadRes = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_JPEG_ID, 'download-url')}`,
      { headers: { [LOCAL_USER_HEADER]: MANAGER_HT_CE } },
    );
    expect(jpegDownloadRes.status).toBe(200);
    const jpegDownload = (await jpegDownloadRes.json()) as { download: { url: string } };
    const jpegBinary = await fetch(jpegDownload.download.url);
    expect(jpegBinary.status).toBe(200);
    expect(jpegBinary.headers.get('content-type')).toBe('image/jpeg');
    expect(Buffer.compare(Buffer.from(await jpegBinary.arrayBuffer()), FICTIONAL_JPEG_BYTES)).toBe(0);

    // 2. Faux PNG (taille exacte, Content-Type image/png, mais octets non-PNG) :
    // rejeté AVANT publication (422), rien n'est publié, puis reprise réussie avec le vrai PNG !
    const fakePngGrantRes = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_FAKE_PNG_ID, 'upload-url')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    const fakePngGrant = (await fakePngGrantRes.json()) as {
      upload: { url: string; headers: Record<string, string> };
    };
    const fakePngPut = await fetch(fakePngGrant.upload.url, {
      method: 'PUT',
      headers: fakePngGrant.upload.headers,
      body: fakePngSameSize,
    });
    expect(fakePngPut.status).toBe(422);

    // Rien n'a été publié : confirm -> 422 et download-url -> 409.
    const confirmAfterInvalid = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_FAKE_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmAfterInvalid.status).toBe(422);

    const downloadAfterInvalid = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_FAKE_PNG_ID, 'download-url')}`,
      { headers: { [LOCAL_USER_HEADER]: MANAGER_HT_CE } },
    );
    expect(downloadAfterInvalid.status).toBe(409);

    // Reprise possible avec le vrai PNG sur la même clé : PUT -> 200, confirm -> 200, lecture exacte.
    const validRetryPut = await fetch(fakePngGrant.upload.url, {
      method: 'PUT',
      headers: fakePngGrant.upload.headers,
      body: FICTIONAL_PNG_BYTES,
    });
    expect(validRetryPut.status).toBe(200);

    const confirmAfterRetry = await fetch(
      `${apiBaseUrl}${attachmentPath(FARM_HT, TASK_HT_IN_PROGRESS, PHOTO_FAKE_PNG_ID, 'confirm')}`,
      { method: 'POST', headers: { [LOCAL_USER_HEADER]: EMPLOYEE_HT } },
    );
    expect(confirmAfterRetry.status).toBe(200);

    // 3. Expiration du lien présigné après 301 s -> 403 FORBIDDEN.
    currentNow = new Date(FIXED_NOW.getTime() + 301 * 1000);
    const expiredDownload = await fetch(jpegDownload.download.url);
    expect(expiredDownload.status).toBe(403);
  });

  it('rejette à la confirmation (422) un objet présent en stockage mais aux octets non conformes au MIME déclaré', async () => {
    const { app, memoryAttachments } = await buildLocalApp();
    const rPath = reportPath(FARM_HT, TASK_HT_TODO);
    const corruptBytes = Buffer.alloc(68, 0x42);

    const created = await call(app, rPath, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'confirm-corrupt-object-key' },
      body: {
        comment: 'Vérification côté confirm (cas S3).',
        photos: [
          {
            id: PHOTO_PNG_ID,
            fileName: 'corrompu.png',
            mimeType: 'image/png',
            sizeBytes: corruptBytes.length,
          },
        ],
      },
    });
    expect(created.status).toBe(201);
    const report = created.body as { photos: Array<{ storageKey: string }> };
    const firstPhoto = report.photos[0];
    if (!firstPhoto) throw new Error('Photo attendue.');
    memoryAttachments.putRawObject(firstPhoto.storageKey, corruptBytes, 'image/png');

    const confirmRes = await call(app, attachmentPath(FARM_HT, TASK_HT_TODO, PHOTO_PNG_ID, 'confirm'), {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(confirmRes.status).toBe(422);
  });
});
