import type {
  APIGatewayProxyEventV2,
  APIGatewayProxyEventV2WithJWTAuthorizer,
  APIGatewayProxyStructuredResultV2,
} from 'aws-lambda';
import { unavailableRepositories } from './adapters/unavailable.js';
import { createApp, type App } from './app.js';
import { unconfiguredWeatherProvider } from './modules/weather/provider.js';
import type { Identity } from './shared/http.js';
import { consoleJsonLogger } from './shared/logger.js';

type ApiEvent = APIGatewayProxyEventV2 | APIGatewayProxyEventV2WithJWTAuthorizer;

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
    const response = await app.handle({
      method: event.requestContext.http.method.toUpperCase(),
      path: event.rawPath,
      query: event.queryStringParameters ?? {},
      headers,
      requestId: event.requestContext.requestId,
      identity: identityFromEvent(event),
    });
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
