import { createHash, createHmac, randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';
import { createWriteStream } from 'node:fs';
import { link, mkdir, open, readFile, rename, rm, stat, writeFile } from 'node:fs/promises';
import { createServer, type IncomingMessage, type Server, type ServerResponse } from 'node:http';
import type { AddressInfo } from 'node:net';
import path from 'node:path';
import {
  detectImageMimeType,
  type AllowedPhotoMimeType,
  type AttachmentStorage,
  type CreateDownloadGrantInput,
  type CreateUploadGrantInput,
  type SignedHttpTransfer,
  type StoredAttachmentInspection,
} from '../../modules/tasks/attachment-storage.js';
import { TASK_REPORT_MAX_PHOTO_BYTES } from '../../modules/tasks/report-model.js';

const PRIVATE_KEY_PATTERN =
  /^org\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/farms\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/tasks\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}(?:\/revisions\/[1-9]\d*)?\/attachments\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/;

const LOCAL_ORIGIN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

function assertValidStorageKey(storageKey: string): string {
  if (!PRIVATE_KEY_PATTERN.test(storageKey)) {
    throw new Error('Clé de stockage privé invalide.');
  }
  return storageKey;
}

function sanitizeFileNameForHeader(fileName: string): string {
  return fileName.replaceAll(/[^A-Za-z0-9._-]/g, '_');
}

function signCanonical(secret: Buffer, payload: string): string {
  return createHmac('sha256', secret).update(payload).digest('hex');
}

function verifySignature(secret: Buffer, payload: string, providedHex: string | null): boolean {
  if (!providedHex || !/^[0-9a-f]{64}$/.test(providedHex)) return false;
  const expected = createHmac('sha256', secret).update(payload).digest();
  const provided = Buffer.from(providedHex, 'hex');
  return expected.length === provided.length && timingSafeEqual(expected, provided);
}

export interface LocalPrivateAttachmentStorageOptions {
  /** Répertoire isolé dédié exclusivement aux pièces jointes privées (ex. dossier temporaire unique). */
  readonly rootDir: string;
  readonly host?: string;
  readonly port?: number;
  readonly now?: () => Date;
}

export interface LocalPrivateAttachmentStorage extends AttachmentStorage {
  readonly baseUrl: string;
  readonly rootDir: string;
  close(): Promise<void>;
}

interface StoredMeta {
  readonly contentType: string;
  readonly sizeBytes: number;
  readonly sha256: string;
}

/**
 * Stockage privé local sur disque isolé avec serveur HTTP loopback signé (HMAC-SHA256),
 * reproduisant le modèle S3 privé :
 * - URL présignées PUT/GET à durée de vie courte, aucun accès anonyme ;
 * - validation binaire (taille + magic bytes JPEG/PNG) avant publication ;
 * - objet immuable dès sa première publication complète valide (répétition identique = 200,
 *   contenu différent = 409 sans jamais écraser le fichier publié) ;
 * - métadonnées publiées avant le lien binaire final (aucune fenêtre d'incohérence) et
 *   nettoyage systématique en cas d'interruption ou d'erreur d'E/S.
 */
export async function createLocalPrivateAttachmentStorage(
  options: LocalPrivateAttachmentStorageOptions,
): Promise<LocalPrivateAttachmentStorage> {
  const rootDir = path.resolve(options.rootDir);
  await mkdir(rootDir, { recursive: true });
  const secret = randomBytes(32);
  const now = options.now ?? (() => new Date());
  const keyLocks = new Map<string, Promise<void>>();

  async function withKeyLock<T>(storageKey: string, task: () => Promise<T>): Promise<T> {
    const previous = keyLocks.get(storageKey) ?? Promise.resolve();
    let release!: () => void;
    const current = new Promise<void>((resolve) => {
      release = resolve;
    });
    const chained = previous.then(() => current);
    keyLocks.set(storageKey, chained);
    await previous;
    try {
      return await task();
    } finally {
      release();
      if (keyLocks.get(storageKey) === chained) {
        keyLocks.delete(storageKey);
      }
    }
  }

  function resolveObjectPath(storageKey: string): { filePath: string; metaPath: string } {
    assertValidStorageKey(storageKey);
    const filePath = path.resolve(rootDir, storageKey);
    const metaPath = `${filePath}.meta.json`;
    if (!filePath.startsWith(`${rootDir}${path.sep}`)) {
      throw new Error('Chemin de stockage hors du répertoire isolé.');
    }
    return { filePath, metaPath };
  }

  function buildPutCanonical(
    storageKey: string,
    expMs: number,
    contentType: string,
    sizeBytes: number,
  ): string {
    return `PUT\n${storageKey}\n${expMs}\n${contentType}\n${sizeBytes}`;
  }

  function buildGetCanonical(
    storageKey: string,
    expMs: number,
    contentType: string,
    fileName: string,
  ): string {
    return `GET\n${storageKey}\n${expMs}\n${contentType}\n${fileName}`;
  }

  async function readExistingPublished(
    filePath: string,
    metaPath: string,
  ): Promise<{ sha256: string; contentType: string | null } | null> {
    try {
      const fileStat = await stat(filePath);
      if (!fileStat.isFile()) return null;
    } catch {
      return null;
    }
    try {
      const metaRaw = JSON.parse(await readFile(metaPath, 'utf8')) as Partial<StoredMeta>;
      if (typeof metaRaw.sha256 === 'string' && typeof metaRaw.contentType === 'string') {
        return { sha256: metaRaw.sha256, contentType: metaRaw.contentType };
      }
    } catch {
      // Fallback sur le calcul du SHA-256 du fichier publié si métadonnées absentes.
    }
    const existingBytes = await readFile(filePath);
    return {
      sha256: createHash('sha256').update(existingBytes).digest('hex'),
      contentType: null,
    };
  }

  async function handlePut(
    req: IncomingMessage,
    res: ServerResponse,
    storageKey: string,
    params: URLSearchParams,
  ): Promise<void> {
    const expMs = Number(params.get('exp'));
    const expectedContentType = params.get('ct');
    const expectedSizeBytes = Number(params.get('len'));
    const sig = params.get('sig');

    if (
      !Number.isFinite(expMs) ||
      (expectedContentType !== 'image/jpeg' && expectedContentType !== 'image/png') ||
      !Number.isInteger(expectedSizeBytes) ||
      expectedSizeBytes < 1 ||
      expectedSizeBytes > TASK_REPORT_MAX_PHOTO_BYTES
    ) {
      res
        .writeHead(403, { 'content-type': 'application/json; charset=utf-8' })
        .end(JSON.stringify({ code: 'FORBIDDEN', message: 'Lien de transfert invalide.' }));
      return;
    }

    const canonical = buildPutCanonical(storageKey, expMs, expectedContentType, expectedSizeBytes);
    if (!verifySignature(secret, canonical, sig) || now().getTime() > expMs) {
      res
        .writeHead(403, { 'content-type': 'application/json; charset=utf-8' })
        .end(JSON.stringify({ code: 'FORBIDDEN', message: 'Lien de transfert expiré ou non autorisé.' }));
      return;
    }

    const reqContentType = (req.headers['content-type'] ?? '').split(';')[0]?.trim().toLowerCase();
    if (reqContentType !== expectedContentType) {
      res
        .writeHead(403, { 'content-type': 'application/json; charset=utf-8', connection: 'close' })
        .end(
          JSON.stringify({ code: 'FORBIDDEN', message: 'En-tête Content-Type non conforme à la signature.' }),
        );
      return;
    }

    const declaredLengthHeader = req.headers['content-length'];
    if (declaredLengthHeader !== undefined) {
      const declaredLength = Number(declaredLengthHeader);
      if (!Number.isInteger(declaredLength) || declaredLength !== expectedSizeBytes) {
        res.writeHead(400, { 'content-type': 'application/json; charset=utf-8', connection: 'close' }).end(
          JSON.stringify({
            code: 'VALIDATION_FAILED',
            message: 'En-tête Content-Length non conforme à la taille signée.',
          }),
        );
        return;
      }
    }

    const { filePath, metaPath } = resolveObjectPath(storageKey);
    await mkdir(path.dirname(filePath), { recursive: true });
    const tmpPath = `${filePath}.tmp-${randomUUID()}`;
    let tmpMetaPath: string | null = null;
    let writer: ReturnType<typeof createWriteStream> | null = null;

    try {
      writer = createWriteStream(tmpPath, { flags: 'wx' });
      const activeWriter = writer;
      const hash = createHash('sha256');
      const headerBuf = Buffer.alloc(16);
      let headerLength = 0;
      let receivedBytes = 0;
      let tooLarge = false;
      let writerErrored = false;

      const transferOutcome = await new Promise<'end' | 'aborted' | 'io_error'>((resolve) => {
        let settled = false;
        const finish = (outcome: 'end' | 'aborted' | 'io_error') => {
          if (settled) return;
          settled = true;
          req.off('data', onData);
          req.off('end', onEnd);
          req.off('aborted', onAbort);
          req.off('error', onAbort);
          req.off('close', onClose);
          activeWriter.off('error', onWriterError);
          resolve(outcome);
        };

        const onWriterError = () => {
          writerErrored = true;
          finish('io_error');
        };

        const onData = (chunk: Buffer | string) => {
          if (tooLarge || writerErrored) return;
          const buf = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
          receivedBytes += buf.length;
          if (receivedBytes > expectedSizeBytes || receivedBytes > TASK_REPORT_MAX_PHOTO_BYTES) {
            tooLarge = true;
            return;
          }
          if (headerLength < headerBuf.length) {
            const toCopy = Math.min(headerBuf.length - headerLength, buf.length);
            buf.copy(headerBuf, headerLength, 0, toCopy);
            headerLength += toCopy;
          }
          hash.update(buf);
          activeWriter.write(buf);
        };

        const onEnd = () => finish('end');
        const onAbort = () => finish('aborted');
        const onClose = () => finish(req.complete ? 'end' : 'aborted');

        activeWriter.on('error', onWriterError);

        if (req.readableEnded) {
          finish('end');
          return;
        }
        if (req.destroyed || req.errored) {
          finish('aborted');
          return;
        }

        req.on('data', onData);
        req.once('end', onEnd);
        req.once('aborted', onAbort);
        req.once('error', onAbort);
        req.once('close', onClose);
      });

      // Garde un gestionnaire d'erreur silencieux sur le writer jusqu'à sa fermeture complète.
      const onCloseError = () => {
        writerErrored = true;
      };
      activeWriter.on('error', onCloseError);

      const closeWriter = async (destroy: boolean): Promise<boolean> => {
        try {
          if (activeWriter.closed) {
            return !writerErrored;
          }
          await new Promise<void>((resolve) => {
            activeWriter.once('close', () => resolve());
            if (destroy) {
              activeWriter.destroy();
            } else {
              activeWriter.end();
            }
          });
          return !writerErrored;
        } finally {
          activeWriter.off('error', onCloseError);
        }
      };

      if (transferOutcome === 'io_error' || writerErrored) {
        await closeWriter(true);
        if (!res.destroyed && !res.writableEnded) {
          res.writeHead(500, { 'content-type': 'application/json; charset=utf-8', connection: 'close' }).end(
            JSON.stringify({
              code: 'INTERNAL_ERROR',
              message: 'Erreur d’écriture dans le stockage privé.',
            }),
          );
        }
        return;
      }

      if (transferOutcome === 'aborted') {
        await closeWriter(true);
        return;
      }

      if (tooLarge || receivedBytes !== expectedSizeBytes) {
        await closeWriter(true);
        if (!res.destroyed && !res.writableEnded) {
          res.writeHead(400, { 'content-type': 'application/json; charset=utf-8', connection: 'close' }).end(
            JSON.stringify({
              code: 'VALIDATION_FAILED',
              message: 'Nombre d’octets transférés différent de la taille attendue.',
            }),
          );
        }
        return;
      }

      // Valide les octets réels (magic bytes) et le MIME AVANT publication pour autoriser une reprise après fichier invalide.
      const detectedMime = detectImageMimeType(headerBuf.subarray(0, headerLength));
      if (detectedMime !== expectedContentType) {
        await closeWriter(true);
        if (!res.destroyed && !res.writableEnded) {
          res.writeHead(422, { 'content-type': 'application/json; charset=utf-8', connection: 'close' }).end(
            JSON.stringify({
              code: 'BUSINESS_RULE_VIOLATION',
              message: 'Le contenu binaire transféré ne correspond pas au format JPEG ou PNG attendu.',
            }),
          );
        }
        return;
      }

      const closedCleanly = await closeWriter(false);
      if (!closedCleanly) {
        if (!res.destroyed && !res.writableEnded) {
          res
            .writeHead(500, { 'content-type': 'application/json; charset=utf-8', connection: 'close' })
            .end(
              JSON.stringify({ code: 'INTERNAL_ERROR', message: 'Erreur de fermeture du stockage privé.' }),
            );
        }
        return;
      }

      const sha256 = hash.digest('hex');

      // Section critique par clé : immuabilité dès la première publication complète valide,
      // et métadonnées publiées avant le lien binaire atomique (aucune fenêtre d'incohérence).
      const publishOutcome = await withKeyLock(
        storageKey,
        async (): Promise<'published' | 'identical' | 'conflict'> => {
          const existing = await readExistingPublished(filePath, metaPath);
          if (existing) {
            if (
              existing.sha256 === sha256 &&
              (existing.contentType === null || existing.contentType === expectedContentType)
            ) {
              return 'identical';
            }
            return 'conflict';
          }

          tmpMetaPath = `${metaPath}.tmp-${randomUUID()}`;
          const meta: StoredMeta = {
            contentType: expectedContentType,
            sizeBytes: receivedBytes,
            sha256,
          };
          await writeFile(tmpMetaPath, JSON.stringify(meta), 'utf8');
          await rename(tmpMetaPath, metaPath);
          tmpMetaPath = null;

          try {
            // link() est atomique et exclusif (EEXIST) : ne remplace jamais un objet déjà publié.
            await link(tmpPath, filePath);
          } catch (linkError) {
            const code = (linkError as { code?: unknown }).code;
            if (code === 'EEXIST') {
              const concurrent = await readExistingPublished(filePath, metaPath);
              if (concurrent && concurrent.sha256 === sha256) {
                return 'identical';
              }
              return 'conflict';
            }
            await rm(metaPath, { force: true });
            throw linkError;
          }
          return 'published';
        },
      );

      if (publishOutcome === 'conflict') {
        if (!res.destroyed && !res.writableEnded) {
          res.writeHead(409, { 'content-type': 'application/json; charset=utf-8', connection: 'close' }).end(
            JSON.stringify({
              code: 'CONFLICT',
              message: 'Un fichier différent a déjà été publié pour cette pièce jointe.',
            }),
          );
        }
        return;
      }

      if (!res.destroyed && !res.writableEnded) {
        res
          .writeHead(200, {
            etag: `"${sha256}"`,
            'cache-control': 'no-store',
          })
          .end();
      }
    } catch {
      if (writer && !writer.closed) {
        writer.destroy();
      }
      if (!res.destroyed && !res.writableEnded) {
        res
          .writeHead(500, { 'content-type': 'application/json; charset=utf-8', connection: 'close' })
          .end(JSON.stringify({ code: 'INTERNAL_ERROR', message: 'Erreur d’E/S dans le stockage privé.' }));
      }
    } finally {
      await rm(tmpPath, { force: true });
      if (tmpMetaPath) {
        await rm(tmpMetaPath, { force: true });
      }
    }
  }

  async function handleGet(
    _req: IncomingMessage,
    res: ServerResponse,
    storageKey: string,
    params: URLSearchParams,
  ): Promise<void> {
    const expMs = Number(params.get('exp'));
    const expectedContentType = params.get('ct');
    const fileName = params.get('fn');
    const sig = params.get('sig');

    if (!Number.isFinite(expMs) || !expectedContentType || !fileName) {
      res
        .writeHead(403, { 'content-type': 'application/json; charset=utf-8' })
        .end(JSON.stringify({ code: 'FORBIDDEN', message: 'Lien de lecture invalide.' }));
      return;
    }

    const canonical = buildGetCanonical(storageKey, expMs, expectedContentType, fileName);
    if (!verifySignature(secret, canonical, sig) || now().getTime() > expMs) {
      res
        .writeHead(403, { 'content-type': 'application/json; charset=utf-8' })
        .end(JSON.stringify({ code: 'FORBIDDEN', message: 'Lien de lecture expiré ou non autorisé.' }));
      return;
    }

    const { filePath } = resolveObjectPath(storageKey);
    let data: Buffer;
    try {
      data = await readFile(filePath);
    } catch {
      res
        .writeHead(404, { 'content-type': 'application/json; charset=utf-8' })
        .end(JSON.stringify({ code: 'NOT_FOUND', message: 'Pièce jointe introuvable.' }));
      return;
    }

    if (!res.destroyed && !res.writableEnded) {
      res
        .writeHead(200, {
          'content-type': expectedContentType,
          'content-length': String(data.length),
          'content-disposition': `inline; filename="${sanitizeFileNameForHeader(fileName)}"`,
          'cache-control': 'private, no-store',
          'x-content-type-options': 'nosniff',
        })
        .end(data);
    }
  }

  const server: Server = createServer((req, res) => {
    void (async () => {
      const origin = req.headers.origin;
      if (origin && LOCAL_ORIGIN.test(origin)) {
        res.setHeader('access-control-allow-origin', origin);
        res.setHeader('vary', 'Origin');
        res.setHeader('access-control-allow-methods', 'GET,PUT,OPTIONS');
        res.setHeader('access-control-allow-headers', 'content-type,content-length');
        res.setHeader('access-control-max-age', '300');
      }
      if (req.method === 'OPTIONS') {
        res.writeHead(204).end();
        return;
      }

      const url = new URL(req.url ?? '/', 'http://127.0.0.1');
      if (!url.pathname.startsWith('/objects/')) {
        res
          .writeHead(404, { 'content-type': 'application/json; charset=utf-8' })
          .end(JSON.stringify({ code: 'NOT_FOUND', message: 'Ressource introuvable.' }));
        return;
      }
      const storageKey = decodeURIComponent(url.pathname.slice('/objects/'.length));
      if (!PRIVATE_KEY_PATTERN.test(storageKey)) {
        res
          .writeHead(403, { 'content-type': 'application/json; charset=utf-8' })
          .end(JSON.stringify({ code: 'FORBIDDEN', message: 'Clé de stockage non autorisée.' }));
        return;
      }

      const method = (req.method ?? 'GET').toUpperCase();
      if (method === 'PUT') {
        await handlePut(req, res, storageKey, url.searchParams);
        return;
      }
      if (method === 'GET') {
        await handleGet(req, res, storageKey, url.searchParams);
        return;
      }
      res.writeHead(405).end();
    })().catch(() => {
      if (!res.destroyed && !res.writableEnded) {
        res.writeHead(500).end();
      }
    });
  });

  const host = options.host ?? '127.0.0.1';
  const port = options.port ?? 0;
  await new Promise<void>((resolve) => server.listen(port, host, resolve));
  const actualPort = (server.address() as AddressInfo).port;
  const baseUrl = `http://${host}:${actualPort}`;

  return {
    baseUrl,
    rootDir,
    async createUploadGrant(input: CreateUploadGrantInput): Promise<SignedHttpTransfer> {
      assertValidStorageKey(input.storageKey);
      const expMs = input.now.getTime() + input.expiresInSeconds * 1000;
      const sig = signCanonical(
        secret,
        buildPutCanonical(input.storageKey, expMs, input.contentType, input.sizeBytes),
      );
      const query = new URLSearchParams({
        exp: String(expMs),
        ct: input.contentType,
        len: String(input.sizeBytes),
        sig,
      });
      return {
        method: 'PUT',
        url: `${baseUrl}/objects/${input.storageKey}?${query.toString()}`,
        headers: {
          'content-type': input.contentType,
          'content-length': String(input.sizeBytes),
        },
        expiresAt: new Date(expMs).toISOString(),
      };
    },

    async createDownloadGrant(input: CreateDownloadGrantInput): Promise<SignedHttpTransfer> {
      assertValidStorageKey(input.storageKey);
      const expMs = input.now.getTime() + input.expiresInSeconds * 1000;
      const safeName = sanitizeFileNameForHeader(input.fileName);
      const sig = signCanonical(
        secret,
        buildGetCanonical(input.storageKey, expMs, input.contentType, safeName),
      );
      const query = new URLSearchParams({
        exp: String(expMs),
        ct: input.contentType,
        fn: safeName,
        sig,
      });
      return {
        method: 'GET',
        url: `${baseUrl}/objects/${input.storageKey}?${query.toString()}`,
        headers: {},
        expiresAt: new Date(expMs).toISOString(),
      };
    },

    async inspectObject(storageKey: string): Promise<StoredAttachmentInspection | null> {
      const { filePath, metaPath } = resolveObjectPath(storageKey);
      let fileStat;
      try {
        fileStat = await stat(filePath);
      } catch {
        return null;
      }
      if (!fileStat.isFile()) return null;

      let contentType: string | null = null;
      try {
        const metaRaw = JSON.parse(await readFile(metaPath, 'utf8')) as Partial<StoredMeta>;
        if (typeof metaRaw.contentType === 'string') {
          contentType = metaRaw.contentType;
        }
      } catch {
        contentType = null;
      }

      const handle = await open(filePath, 'r');
      try {
        const headerLength = Math.min(16, fileStat.size);
        const headerBytes = Buffer.alloc(headerLength);
        const { bytesRead } = await handle.read(headerBytes, 0, headerLength, 0);
        return {
          exists: true,
          sizeBytes: fileStat.size,
          contentType,
          headerBytes: headerBytes.subarray(0, bytesRead),
        };
      } finally {
        await handle.close();
      }
    },

    async close(): Promise<void> {
      await new Promise<void>((resolve) => server.close(() => resolve()));
    },
  };
}

export interface MemoryAttachmentStorage extends AttachmentStorage {
  putRawObject(storageKey: string, bytes: Uint8Array, contentType: AllowedPhotoMimeType | string): void;
  getRawObject(storageKey: string): { bytes: Uint8Array; contentType: string } | undefined;
  size(): number;
}

/**
 * Adaptateur mémoire rapide pour les tests unitaires / de contrat sans serveur réseau.
 */
export function createMemoryAttachmentStorage(
  baseUrl = 'https://attachments.local.test',
): MemoryAttachmentStorage {
  const objects = new Map<string, { bytes: Uint8Array; contentType: string }>();

  return {
    putRawObject(storageKey, bytes, contentType) {
      assertValidStorageKey(storageKey);
      objects.set(storageKey, { bytes: Uint8Array.from(bytes), contentType });
    },
    getRawObject(storageKey) {
      return objects.get(storageKey);
    },
    size() {
      return objects.size;
    },
    async createUploadGrant(input) {
      assertValidStorageKey(input.storageKey);
      const expiresAt = new Date(input.now.getTime() + input.expiresInSeconds * 1000).toISOString();
      return {
        method: 'PUT',
        url: `${baseUrl}/objects/${input.storageKey}?sig=memory-put`,
        headers: {
          'content-type': input.contentType,
          'content-length': String(input.sizeBytes),
        },
        expiresAt,
      };
    },
    async createDownloadGrant(input) {
      assertValidStorageKey(input.storageKey);
      const expiresAt = new Date(input.now.getTime() + input.expiresInSeconds * 1000).toISOString();
      return {
        method: 'GET',
        url: `${baseUrl}/objects/${input.storageKey}?sig=memory-get`,
        headers: {},
        expiresAt,
      };
    },
    async inspectObject(storageKey) {
      assertValidStorageKey(storageKey);
      const stored = objects.get(storageKey);
      if (!stored) return null;
      return {
        exists: true,
        sizeBytes: stored.bytes.length,
        contentType: stored.contentType,
        headerBytes: stored.bytes.subarray(0, Math.min(16, stored.bytes.length)),
      };
    },
  };
}
