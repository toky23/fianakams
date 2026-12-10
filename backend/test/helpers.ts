import {
  createMemoryAttachmentStorage,
  type MemoryAttachmentStorage,
} from '../src/adapters/local-storage/private-attachment-storage.js';
import {
  createFixtureRepositories,
  loadFixtures,
  type FixtureData,
} from '../src/adapters/memory/fixtures.js';
import { createApp, type App } from '../src/app.js';
import type { AttachmentStorage } from '../src/modules/tasks/attachment-storage.js';
import { demoWeatherProvider } from '../src/modules/weather/demo-provider.js';
import type { WeatherProvider } from '../src/modules/weather/provider.js';
import type { HttpResponse } from '../src/shared/http.js';
import { silentLogger } from '../src/shared/logger.js';

export const ORG_A = '00000000-0000-4000-8000-000000000001';
export const ORG_B = '00000000-0000-4000-8000-000000000002';
export const ADMIN_A = '00000000-0000-4000-8000-000000000101';
export const MEMBER_A = '00000000-0000-4000-8000-000000000102';
export const EMPLOYEE_HT = '00000000-0000-4000-8000-000000000103';
export const MANAGER_HT_CE = '00000000-0000-4000-8000-000000000104';
export const EMPLOYEE_CE = '00000000-0000-4000-8000-000000000105';
export const ADMIN_B = '00000000-0000-4000-8000-000000000201';

export const FARM_HT = '00000000-0000-4000-8000-000000001001';
export const FARM_CE = '00000000-0000-4000-8000-000000001002';
export const FARM_SO = '00000000-0000-4000-8000-000000001003';
export const FARM_B = '00000000-0000-4000-8000-000000001009';
export const LAND_HT_MAIN = '00000000-0000-4000-8000-000000001101';
export const LAND_CE_REMOTE = '00000000-0000-4000-8000-000000001103';

/** 15 h à Antananarivo (UTC+3). */
export const FIXED_NOW = new Date('2026-11-02T12:00:00.000Z');

export const farmPath = (farmId: string, resource = '') =>
  `/v1/organizations/${ORG_A}/farms/${farmId}${resource ? `/${resource}` : ''}`;

export async function buildLocalApp(
  options: {
    weather?: (data: FixtureData) => WeatherProvider;
    attachments?: AttachmentStorage;
    mutate?: (data: FixtureData) => FixtureData;
  } = {},
): Promise<{ app: App; data: FixtureData; memoryAttachments: MemoryAttachmentStorage }> {
  const loaded = await loadFixtures();
  const data = options.mutate ? options.mutate(loaded) : loaded;
  const memoryAttachments = createMemoryAttachmentStorage();
  const app = createApp({
    mode: 'local',
    repositories: createFixtureRepositories(data),
    weather: options.weather ? options.weather(data) : demoWeatherProvider(data.weatherDemo),
    attachments: options.attachments ?? memoryAttachments,
    logger: silentLogger,
    now: () => FIXED_NOW,
  });
  return { app, data, memoryAttachments };
}

export function call(
  app: App,
  path: string,
  options: {
    userId?: string;
    method?: string;
    query?: Record<string, string>;
    headers?: Record<string, string | undefined>;
    body?: unknown;
  } = {},
): Promise<HttpResponse> {
  return app.handle({
    method: options.method ?? 'GET',
    path,
    query: options.query ?? {},
    headers: options.headers ?? {},
    ...(options.body !== undefined ? { body: options.body } : {}),
    requestId: 'test-request',
    identity: options.userId ? { userId: options.userId } : null,
  });
}

export function body<T = Record<string, unknown>>(response: HttpResponse): T {
  return response.body as T;
}
