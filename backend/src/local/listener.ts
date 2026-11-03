import { randomUUID } from 'node:crypto';
import type { IncomingMessage, ServerResponse } from 'node:http';
import type { App } from '../app.js';
import type { Identity } from '../shared/http.js';
import { UuidSchema } from '../shared/schemas.js';

export const LOCAL_USER_HEADER = 'x-fianakams-local-user';

const LOCAL_ORIGIN = /^http:\/\/(localhost|127\.0\.0\.1)(:\d+)?$/;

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
    const response = await app.handle({
      method: (req.method ?? 'GET').toUpperCase(),
      path: url.pathname,
      query: Object.fromEntries(url.searchParams.entries()),
      headers,
      requestId: randomUUID(),
      identity: localIdentity(headers[LOCAL_USER_HEADER]),
    });
    res.writeHead(response.status, response.headers).end(JSON.stringify(response.body));
  };
}
