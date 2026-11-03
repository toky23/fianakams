import { createServer, type Server } from 'node:http';
import type { AddressInfo } from 'node:net';
import { afterAll, beforeAll, describe, expect, it } from 'vitest';
import { createLocalRequestListener, LOCAL_USER_HEADER } from '../src/local/listener.js';
import { ADMIN_A, buildLocalApp } from './helpers.js';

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

describe('serveur local HTTP', () => {
  it('accepte l’identité fictive par en-tête et autorise une origine localhost', async () => {
    const response = await fetch(`${baseUrl}/v1/me/organizations`, {
      headers: { [LOCAL_USER_HEADER]: ADMIN_A, origin: 'http://localhost:8085' },
    });
    expect(response.status).toBe(200);
    expect(response.headers.get('access-control-allow-origin')).toBe('http://localhost:8085');
    expect(response.headers.get('x-request-id')).toBeTruthy();
  });

  it('n’autorise pas une origine non locale', async () => {
    const response = await fetch(`${baseUrl}/v1/health`, { headers: { origin: 'https://example.com' } });
    expect(response.headers.get('access-control-allow-origin')).toBeNull();
  });

  it('refuse un en-tête d’identité mal formé', async () => {
    const response = await fetch(`${baseUrl}/v1/me/organizations`, {
      headers: { [LOCAL_USER_HEADER]: 'admin' },
    });
    expect(response.status).toBe(401);
  });
});
