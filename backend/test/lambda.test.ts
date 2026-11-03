import type { APIGatewayProxyEventV2 } from 'aws-lambda';
import { describe, expect, it } from 'vitest';
import { handler } from '../src/lambda.js';
import { ADMIN_A } from './helpers.js';

function event(
  path: string,
  extra: { headers?: Record<string, string>; sub?: string } = {},
): APIGatewayProxyEventV2 {
  return {
    version: '2.0',
    routeKey: '$default',
    rawPath: path,
    rawQueryString: '',
    headers: extra.headers ?? {},
    isBase64Encoded: false,
    requestContext: {
      accountId: '000000000000',
      apiId: 'test',
      domainName: 'example.invalid',
      domainPrefix: 'test',
      http: { method: 'GET', path, protocol: 'HTTP/1.1', sourceIp: '127.0.0.1', userAgent: 'vitest' },
      requestId: 'lambda-request',
      routeKey: '$default',
      stage: '$default',
      time: '',
      timeEpoch: 0,
      ...(extra.sub ? { authorizer: { jwt: { claims: { sub: extra.sub }, scopes: [] } } } : {}),
    } as APIGatewayProxyEventV2['requestContext'],
  };
}

describe('handler Lambda', () => {
  it('répond à la santé en mode aws', async () => {
    const response = await handler(event('/v1/health'));
    expect(response.statusCode).toBe(200);
    expect(JSON.parse(response.body ?? '{}')).toMatchObject({ status: 'ok', mode: 'aws' });
  });

  it('ignore l’en-tête d’identité locale : sans JWT, la requête est refusée', async () => {
    const response = await handler(
      event('/v1/me/organizations', { headers: { 'X-Fianakams-Local-User': ADMIN_A } }),
    );
    expect(response.statusCode).toBe(401);
  });

  it('n’embarque aucune donnée fictive : la persistance répond 501 tant que DynamoDB n’est pas branché', async () => {
    const response = await handler(event('/v1/me/organizations', { sub: ADMIN_A }));
    expect(response.statusCode).toBe(501);
    expect(JSON.parse(response.body ?? '{}')).toMatchObject({
      code: 'NOT_IMPLEMENTED',
      requestId: 'lambda-request',
    });
  });
});
