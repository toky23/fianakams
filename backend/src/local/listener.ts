import { randomUUID } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import type { App } from '../app.js';
import { errors } from '../shared/errors.js';
import { errorResponse, MAX_JSON_BODY_BYTES, type Identity } from '../shared/http.js';
import { UuidSchema } from '../shared/schemas.js';

export const LOCAL_USER_HEADER = 'x-fianakams-local-user';

const LOCAL_ORIGIN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

type ReadJsonBodyResult =
  | { ok: true; body: unknown }
  | { ok: false; aborted: true }
  | { ok: false; aborted?: false; error: ReturnType<typeof errors.validation>; closeConnection?: boolean };

async function readJsonBody(req: IncomingMessage): Promise<ReadJsonBodyResult> {
  const declaredLength = Number(req.headers['content-length']);
  const chunks: Buffer[] = [];
  let totalBytes = 0;
  let tooLarge = Number.isFinite(declaredLength) && declaredLength > MAX_JSON_BODY_BYTES;

  const outcome = await new Promise<'end' | 'aborted'>((resolve) => {
    let settled = false;
    const finish = (result: 'end' | 'aborted') => {
      if (settled) return;
      settled = true;
      req.off('data', onData);
      req.off('end', onEnd);
      req.off('aborted', onAbort);
      req.off('error', onAbort);
      req.off('close', onClose);
      if (result === 'aborted') {
        chunks.length = 0;
      }
      resolve(result);
    };

    const onData = (chunk: Buffer | string) => {
      if (tooLarge) return;
      const buffer = Buffer.isBuffer(chunk) ? chunk : Buffer.from(chunk);
      totalBytes += buffer.length;
      if (totalBytes > MAX_JSON_BODY_BYTES) {
        tooLarge = true;
        chunks.length = 0;
        return;
      }
      chunks.push(buffer);
    };

    const onEnd = () => finish('end');
    const onAbort = () => finish('aborted');
    const onClose = () => {
      finish(req.complete ? 'end' : 'aborted');
    };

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

  if (outcome === 'aborted') {
    return { ok: false, aborted: true };
  }

  if (tooLarge) {
    return {
      ok: false,
      error: errors.validation({ body: ['Corps de requête trop volumineux.'] }),
      closeConnection: true,
    };
  }
  if (totalBytes === 0) {
    return { ok: true, body: undefined };
  }
  try {
    return { ok: true, body: JSON.parse(Buffer.concat(chunks).toString('utf8')) as unknown };
  } catch {
    return { ok: false, error: errors.validation({ body: ['Corps JSON invalide.'] }) };
  }
}

/** Identité fictive acceptée uniquement par le serveur de développement, jamais par la Lambda. */
export function localIdentity(headerValue: string | undefined): Identity | null {
  if (!headerValue) return null;
  return UuidSchema.safeParse(headerValue).success ? { userId: headerValue } : null;
}

export function createLocalRequestListener(app: App) {
  return async (req: IncomingMessage, res: ServerResponse): Promise<void> => {
    const origin = req.headers.origin;
    if (origin && LOCAL_ORIGIN.test(origin)) {
      res.setHeader('access-control-allow-origin', origin);
      res.setHeader('vary', 'Origin');
      res.setHeader('access-control-allow-methods', 'GET,POST,PATCH,DELETE,OPTIONS');
      res.setHeader(
        'access-control-allow-headers',
        `authorization,content-type,idempotency-key,if-match,${LOCAL_USER_HEADER}`,
      );
      res.setHeader('access-control-expose-headers', 'x-request-id');
    }
    if (req.method === 'OPTIONS') {
      res.writeHead(204).end();
      return;
    }
    const url = new URL(req.url ?? '/', 'http://localhost');
    const headers: Record<string, string | undefined> = {};
    for (const [key, value] of Object.entries(req.headers)) {
      headers[key] = Array.isArray(value) ? value.join(',') : value;
    }
    const method = (req.method ?? 'GET').toUpperCase();
    const requestId = randomUUID();
    const parsedBody =
      method === 'POST' || method === 'PATCH'
        ? await readJsonBody(req)
        : ({ ok: true, body: undefined } as const);
    if (!parsedBody.ok && parsedBody.aborted) {
      return;
    }
    const response = parsedBody.ok
      ? await app.handle({
          method,
          path: url.pathname,
          query: Object.fromEntries(url.searchParams.entries()),
          headers,
          body: parsedBody.body,
          requestId,
          identity: localIdentity(headers[LOCAL_USER_HEADER]),
        })
      : errorResponse(parsedBody.error, requestId);
    if (res.destroyed || res.writableEnded) {
      return;
    }
    const responseHeaders =
      !parsedBody.ok && parsedBody.closeConnection
        ? { ...response.headers, connection: 'close' }
        : response.headers;
    res.writeHead(response.status, responseHeaders).end(JSON.stringify(response.body));
  };
}
