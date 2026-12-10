import type {
  APIGatewayProxyEventV2,
  APIGatewayProxyEventV2WithJWTAuthorizer,
  APIGatewayProxyStructuredResultV2,
} from 'aws-lambda';
import { unavailableRepositories } from './adapters/unavailable.js';
import { createApp, type App } from './app.js';
import { unconfiguredWeatherProvider } from './modules/weather/provider.js';
import { errors } from './shared/errors.js';
import { errorResponse, MAX_JSON_BODY_BYTES, type Identity } from './shared/http.js';
import { consoleJsonLogger } from './shared/logger.js';

type ApiEvent = APIGatewayProxyEventV2 | APIGatewayProxyEventV2WithJWTAuthorizer;

function parseEventBody(
  event: ApiEvent,
): { ok: true; body: unknown } | { ok: false; error: ReturnType<typeof errors.validation> } {
  if (event.body === undefined || event.body === null || event.body === '') {
    return { ok: true, body: undefined };
  }
  const raw = event.isBase64Encoded ? Buffer.from(event.body, 'base64').toString('utf8') : event.body;
  if (Buffer.byteLength(raw, 'utf8') > MAX_JSON_BODY_BYTES) {
    return { ok: false, error: errors.validation({ body: ['Corps de requête trop volumineux.'] }) };
  }
  try {
    return { ok: true, body: JSON.parse(raw) as unknown };
  } catch {
    return { ok: false, error: errors.validation({ body: ['Corps JSON invalide.'] }) };
  }
}

/** Seule source d'identité dans AWS : les claims vérifiés par l'autoriseur JWT d'API Gateway. */
export function identityFromEvent(event: ApiEvent): Identity | null {
  const authorizer = (
    event.requestContext as Partial<APIGatewayProxyEventV2WithJWTAuthorizer['requestContext']>
  ).authorizer;
  const sub = authorizer?.jwt?.claims?.sub;
  return typeof sub === 'string' && sub.length > 0 ? { userId: sub } : null;
}

export function createLambdaHandler(app: App) {
  return async (event: ApiEvent): Promise<APIGatewayProxyStructuredResultV2> => {
    const headers: Record<string, string | undefined> = {};
    for (const [key, value] of Object.entries(event.headers ?? {})) headers[key.toLowerCase()] = value;
    const parsedBody = parseEventBody(event);
    const response = parsedBody.ok
      ? await app.handle({
          method: event.requestContext.http.method.toUpperCase(),
          path: event.rawPath,
          query: event.queryStringParameters ?? {},
          headers,
          body: parsedBody.body,
          requestId: event.requestContext.requestId,
          identity: identityFromEvent(event),
        })
      : errorResponse(parsedBody.error, event.requestContext.requestId);
    return {
      statusCode: response.status,
      headers: response.headers,
      body: JSON.stringify(response.body),
    };
  };
}

export const handler = createLambdaHandler(
  createApp({
    mode: 'aws',
    repositories: unavailableRepositories,
    weather: unconfiguredWeatherProvider,
    logger: consoleJsonLogger,
  }),
);
