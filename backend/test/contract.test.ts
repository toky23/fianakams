import { readFile } from 'node:fs/promises';
import { Ajv2020 } from 'ajv/dist/2020.js';
import addFormatsModule from 'ajv-formats';
import { parse } from 'yaml';
import { beforeAll, describe, expect, it } from 'vitest';
import type { App } from '../src/app.js';
import {
  ADMIN_A,
  EMPLOYEE_HT,
  FARM_CE,
  FARM_HT,
  FARM_SO,
  LAND_CE_REMOTE,
  ORG_A,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

interface OpenApiDocument {
  paths: Record<string, Record<string, { responses: Record<string, { $ref?: string; content?: unknown }> }>>;
  components: { schemas: Record<string, unknown> };
}

const addFormats = addFormatsModule as unknown as (ajv: Ajv2020) => Ajv2020;

let contract: OpenApiDocument;
let ajv: Ajv2020;
let app: App;
let memoryAttachments: Awaited<ReturnType<typeof buildLocalApp>>['memoryAttachments'];

beforeAll(async () => {
  contract = parse(
    await readFile(new URL('../../contracts/openapi.yaml', import.meta.url), 'utf8'),
  ) as OpenApiDocument;
  ajv = addFormats(new Ajv2020({ strict: false, allErrors: true }));
  ajv.addSchema({ $id: 'openapi.json', components: contract.components });
  ({ app, memoryAttachments } = await buildLocalApp());
});

function successSchemaRef(path: string): string {
  const response = contract.paths[path]?.get?.responses['200'] as {
    content: { 'application/json': { schema: { $ref: string } } };
  };
  return response.content['application/json'].schema.$ref;
}

function validate(ref: string, value: unknown): void {
  const validator = ajv.getSchema(`openapi.json${ref}`);
  if (!validator) throw new Error(`Schéma introuvable : ${ref}`);
  const valid = validator(value);
  expect(validator.errors ?? [], JSON.stringify(validator.errors)).toEqual([]);
  expect(valid).toBe(true);
}

describe('contrat OpenAPI', () => {
  it('décrit exactement les routes implémentées', () => {
    const declared = Object.entries(contract.paths)
      .flatMap(([path, methods]) => Object.keys(methods).map((m) => `${m.toUpperCase()} ${path}`))
      .sort();
    const implemented = app.routes.map((r) => `${r.method} ${r.path}`).sort();
    expect(implemented).toEqual(declared);
  });

  const farm = '/v1/organizations/{organizationId}/farms/{farmId}';
  it.each([
    ['/v1/health', '/v1/health', {}],
    ['/v1/me/organizations', '/v1/me/organizations', {}],
    ['/v1/organizations/{organizationId}/farms', `/v1/organizations/${ORG_A}/farms`, {}],
    [farm, farmPath(FARM_HT), {}],
    [`${farm}/lands`, farmPath(FARM_HT, 'lands'), {}],
    [`${farm}/members`, farmPath(FARM_HT, 'members'), {}],
    [`${farm}/plots`, farmPath(FARM_HT, 'plots'), {}],
    [`${farm}/animal-batches`, farmPath(FARM_HT, 'animal-batches'), {}],
    [`${farm}/tasks`, farmPath(FARM_HT, 'tasks'), {}],
    [`${farm}/weather`, farmPath(FARM_HT, 'weather'), {}],
    [`${farm}/weather`, farmPath(FARM_CE, 'weather'), {}],
    [`${farm}/weather`, farmPath(FARM_CE, 'weather'), { landId: LAND_CE_REMOTE }],
    [`${farm}/weather`, farmPath(FARM_SO, 'weather'), {}],
    [
      '/v1/organizations/{organizationId}/consolidated/overview',
      `/v1/organizations/${ORG_A}/consolidated/overview`,
      {},
    ],
    ['/v1/organizations/{organizationId}/notifications', `/v1/organizations/${ORG_A}/notifications`, {}],
    [
      '/v1/organizations/{organizationId}/land-acquisitions',
      `/v1/organizations/${ORG_A}/land-acquisitions`,
      {},
    ],
    ...['1501', '1502', '1503'].flatMap((n) => {
      const path = `/v1/organizations/${ORG_A}/land-acquisitions/00000000-0000-4000-8000-00000000${n}`;
      const route = '/v1/organizations/{organizationId}/land-acquisitions/{acquisitionId}';
      return [
        [route, path, {}],
        [`${route}/financial-summary`, `${path}/financial-summary`, {}],
      ] as Array<[string, string, Record<string, string>]>;
    }),
  ])('la réponse 200 de %s (%s) respecte le schéma', async (contractPath, path, query) => {
    const response = await call(app, path, { userId: ADMIN_A, query: { limit: '2', ...query } });
    expect(response.status).toBe(200);
    validate(successSchemaRef(contractPath), response.body);
  });

  it('POST et GET /tasks/{taskId}/reports respectent les schémas TaskReport et TaskReportList', async () => {
    const taskId = '00000000-0000-4000-8000-000000000801';
    const photoId = '00000000-0000-4000-8000-000000009901';
    const path = farmPath(FARM_HT, `tasks/${taskId}/reports`);
    const payload = {
      comment: 'Collecte terminée (contrat).',
      quantityNote: '40 œufs',
      photos: [
        {
          id: photoId,
          fileName: 'photo-fictive-1.png',
          mimeType: 'image/png',
          sizeBytes: 68,
        },
      ],
    };

    const created = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'contract-test-key-1' },
      body: payload,
    });
    expect(created.status).toBe(201);
    validate('#/components/schemas/TaskReport', created.body);

    const replayed = await call(app, path, {
      method: 'POST',
      userId: EMPLOYEE_HT,
      headers: { 'idempotency-key': 'contract-test-key-1' },
      body: payload,
    });
    expect(replayed.status).toBe(200);
    validate('#/components/schemas/TaskReport', replayed.body);

    const listed = await call(app, path, { userId: ADMIN_A });
    expect(listed.status).toBe(200);
    validate('#/components/schemas/TaskReportList', listed.body);

    const attachmentBase = `${path}/attachments/${photoId}`;
    const uploadGrant = await call(app, `${attachmentBase}/upload-url`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(uploadGrant.status).toBe(200);
    validate('#/components/schemas/TaskReportPhotoUploadResponse', uploadGrant.body);

    // Simule le dépôt des 68 octets PNG dans le stockage privé pour valider confirm + download-url.
    const pngBytes = Buffer.alloc(68);
    Buffer.from([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a]).copy(pngBytes, 0);
    const createdReport = created.body as { photos: Array<{ storageKey: string }> };
    const firstPhoto = createdReport.photos[0];
    if (!firstPhoto) throw new Error('Photo absente de la réponse créée.');
    memoryAttachments.putRawObject(firstPhoto.storageKey, pngBytes, 'image/png');

    const confirmed = await call(app, `${attachmentBase}/confirm`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(confirmed.status).toBe(200);
    validate('#/components/schemas/TaskReportPhoto', confirmed.body);

    const uploadAfterConfirm = await call(app, `${attachmentBase}/upload-url`, {
      method: 'POST',
      userId: EMPLOYEE_HT,
    });
    expect(uploadAfterConfirm.status).toBe(200);
    validate('#/components/schemas/TaskReportPhotoUploadResponse', uploadAfterConfirm.body);

    const downloadGrant = await call(app, `${attachmentBase}/download-url`, {
      userId: ADMIN_A,
    });
    expect(downloadGrant.status).toBe(200);
    validate('#/components/schemas/TaskReportPhotoDownloadResponse', downloadGrant.body);

    const reviewed = await call(app, `${farmPath(FARM_HT, `tasks/${taskId}/reports`)}/review`, {
      method: 'POST',
      userId: ADMIN_A,
      body: { decision: 'validated', reviewNote: 'Contrôle conforme.' },
    });
    expect(reviewed.status).toBe(200);
    validate('#/components/schemas/TaskReport', reviewed.body);
  });

  it('les erreurs respectent le schéma Error', async () => {
    const responses = await Promise.all([
      call(app, '/v1/me/organizations'),
      call(app, '/v1/organizations/pas-un-uuid/farms', { userId: ADMIN_A }),
      call(app, farmPath(FARM_HT, 'plots'), { userId: ADMIN_A, query: { limit: '0' } }),
      call(app, farmPath(FARM_HT, 'members'), { userId: EMPLOYEE_HT }),
      call(app, farmPath(FARM_CE, 'tasks'), { userId: EMPLOYEE_HT }),
      call(app, '/v1/inconnu'),
    ]);
    for (const response of responses) validate('#/components/schemas/Error', response.body);
  });
});
