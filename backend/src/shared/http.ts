import type { AppError } from './errors.js';

export interface Identity {
  /** Identifiant Cognito (`sub`) ou utilisateur fictif en mode local. */
  readonly userId: string;
}

export interface HttpRequest {
  readonly method: string;
  readonly path: string;
  readonly query: Readonly<Record<string, string | undefined>>;
  /** Noms d'en-têtes en minuscules. */
  readonly headers: Readonly<Record<string, string | undefined>>;
  readonly body?: unknown;
  readonly requestId: string;
  readonly identity: Identity | null;
}

/** Taille maximale d'un corps JSON accepté par les routes d'API (64 Kio, jamais d'octets photo). */
export const MAX_JSON_BODY_BYTES = 64 * 1024;

export interface HttpResponse {
  readonly status: number;
  readonly headers: Record<string, string>;
  readonly body: unknown;
}

function baseHeaders(requestId: string): Record<string, string> {
  return {
    'content-type': 'application/json; charset=utf-8',
    'cache-control': 'no-store',
    'x-request-id': requestId,
  };
}

export function jsonResponse(status: number, body: unknown, requestId: string): HttpResponse {
  return { status, headers: baseHeaders(requestId), body };
}

export function errorResponse(error: AppError, requestId: string): HttpResponse {
  return jsonResponse(
    error.status,
    {
      code: error.code,
      message: error.message,
      ...(error.fieldErrors ? { fieldErrors: error.fieldErrors } : {}),
      requestId,
    },
    requestId,
  );
}
