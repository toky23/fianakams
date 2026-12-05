import { readFile } from 'node:fs/promises';
import { Ajv2020 } from 'ajv/dist/2020.js';
import addFormatsModule from 'ajv-formats';
import { parse } from 'yaml';
import { beforeAll, describe, expect, it } from 'vitest';
import { ActivitySchema, FarmSchema } from '../src/modules/farms/model.js';
import { TaskActivitySchema, TaskSchema, type Task } from '../src/modules/tasks/model.js';
import { demoWeatherProvider, materializeDemoSnapshot } from '../src/modules/weather/demo-provider.js';
import { WeatherRuleSchema } from '../src/modules/weather/model.js';
import { evaluateWeatherRules } from '../src/modules/weather/rules.js';
import { ADMIN_A, FARM_HT, FIXED_NOW, body, buildLocalApp, call, farmPath } from './helpers.js';

const NINE = [
  'crops',
  'poultry',
  'pigs',
  'construction',
  'lodging',
  'rental',
  'event',
  'catering',
  'leisure',
] as const;
const SIX_NON_AGRICULTURAL = NINE.slice(3);

const INVALID_TEXTS = [
  'futur',
  '',
  ' ',
  'unknown',
  'Crops',
  ' crops',
  'crops ',
  'LODGING',
  'Lodging',
  'leisure\n',
  'agriculture',
  'crops,lodging',
];
const INVALID_TYPES = [3, 1.5, true, false, ['crops'], { activity: 'crops' }];

const baseTask = {
  id: '00000000-0000-4000-8000-000000000901',
  organizationId: '00000000-0000-4000-8000-000000000001',
  farmId: FARM_HT,
  title: 'Tâche fictive',
  assigneeUserId: '00000000-0000-4000-8000-000000000103',
  localDate: '2026-11-03',
  priority: 'normal' as const,
  status: 'todo' as const,
};

interface OpenApiDocument {
  components: {
    schemas: Record<string, { enum?: string[]; properties?: Record<string, unknown> }>;
  };
}

const addFormats = addFormatsModule as unknown as (ajv: Ajv2020) => Ajv2020;

let contract: OpenApiDocument;
let ajv: Ajv2020;

beforeAll(async () => {
  contract = parse(
    await readFile(new URL('../../contracts/openapi.yaml', import.meta.url), 'utf8'),
  ) as OpenApiDocument;
  ajv = addFormats(new Ajv2020({ strict: false, allErrors: true }));
  ajv.addSchema({ $id: 'openapi.json', components: contract.components });
});

function contractAccepts(ref: string, value: unknown): boolean {
  const validator = ajv.getSchema(`openapi.json#/components/schemas/${ref}`);
  if (!validator) throw new Error(`Schéma introuvable : ${ref}`);
  return validator(value) === true;
}

describe('activité des tâches : validation TypeScript', () => {
  it('accepte les neuf valeurs exactes', () => {
    expect(TaskActivitySchema.options).toEqual([...NINE]);
    for (const activity of NINE) {
      expect(TaskSchema.safeParse({ ...baseTask, activity }).success, activity).toBe(true);
    }
  });

  it('accepte null explicite et le conserve tel quel', () => {
    const parsed = TaskSchema.parse({ ...baseTask, activity: null });
    expect(parsed.activity).toBeNull();
  });

  it('garde la clé obligatoire', () => {
    expect(TaskSchema.safeParse(baseTask).success).toBe(false);
    expect(TaskSchema.safeParse({ ...baseTask, activity: undefined }).success).toBe(false);
  });

  it.each(INVALID_TEXTS)('rejette le texte inconnu %j', (activity) => {
    expect(TaskSchema.safeParse({ ...baseTask, activity }).success).toBe(false);
  });

  it('rejette une valeur non textuelle', () => {
    for (const activity of INVALID_TYPES) {
      expect(TaskSchema.safeParse({ ...baseTask, activity }).success, JSON.stringify(activity)).toBe(false);
    }
  });

  it('reste strict sur les autres champs', () => {
    const task = { ...baseTask, activity: 'lodging' };
    expect(TaskSchema.safeParse({ ...task, extra: 1 }).success).toBe(false);
    expect(TaskSchema.safeParse({ ...task, status: 'inconnu' }).success).toBe(false);
    expect(TaskSchema.safeParse({ ...task, priority: 'urgent' }).success).toBe(false);
    expect(TaskSchema.safeParse({ ...task, title: '' }).success).toBe(false);
  });
});

describe('activité des tâches : contrat OpenAPI', () => {
  it('décrit les mêmes neuf valeurs que le schéma TypeScript', () => {
    expect(contract.components.schemas.TaskActivity?.enum).toEqual([...NINE]);
    expect(contract.components.schemas.Task?.properties?.activity).toEqual({
      oneOf: [{ $ref: '#/components/schemas/TaskActivity' }, { type: 'null' }],
    });
  });

  it('valide comme TaskSchema : neuf valeurs et null acceptés', () => {
    for (const activity of [...NINE, null]) {
      expect(contractAccepts('Task', { ...baseTask, activity }), String(activity)).toBe(true);
    }
  });

  it('valide comme TaskSchema : clé absente, texte inconnu et type non texte refusés', () => {
    expect(contractAccepts('Task', baseTask)).toBe(false);
    for (const activity of [...INVALID_TEXTS, ...INVALID_TYPES]) {
      expect(contractAccepts('Task', { ...baseTask, activity }), JSON.stringify(activity)).toBe(false);
    }
    expect(contractAccepts('Task', { ...baseTask, activity: 'lodging', extra: 1 })).toBe(false);
  });

  it('valide la réponse de la liste des tâches avec des activités non agricoles', async () => {
    const { app } = await buildLocalApp({
      mutate: (data) => ({
        ...data,
        tasks: [
          ...data.tasks,
          ...(SIX_NON_AGRICULTURAL.map<Task>((activity, index) => ({
            ...baseTask,
            id: `00000000-0000-4000-8000-00000000091${index}`,
            activity,
          })) as Task[]),
        ] as Task[],
      }),
    });
    const response = body<{ items: Task[] }>(
      await call(app, farmPath(FARM_HT, 'tasks'), { userId: ADMIN_A }),
    );
    const listed = new Set(response.items.map((t) => t.activity));
    for (const activity of SIX_NON_AGRICULTURAL) expect(listed.has(activity), activity).toBe(true);
    expect(contractAccepts('TaskPage', response)).toBe(true);
  });
});

describe('activités de ferme et météo inchangées', () => {
  it('ActivitySchema et le schéma OpenAPI Activity restent limités aux trois activités agricoles', () => {
    expect(ActivitySchema.options).toEqual(['crops', 'poultry', 'pigs']);
    expect(contract.components.schemas.Activity?.enum).toEqual(['crops', 'poultry', 'pigs']);
    for (const activity of SIX_NON_AGRICULTURAL) {
      expect(ActivitySchema.safeParse(activity).success, activity).toBe(false);
      expect(contractAccepts('Activity', activity), activity).toBe(false);
    }
  });

  it('une ferme refuse toujours une activité non agricole', async () => {
    const { data } = await buildLocalApp();
    const farm = data.farms[0];
    expect(FarmSchema.safeParse(farm).success).toBe(true);
    expect(FarmSchema.safeParse({ ...farm, activities: ['lodging'] }).success).toBe(false);
    expect(contractAccepts('Farm', { ...farm, activities: ['lodging'] })).toBe(false);
  });

  it('une règle météo refuse toujours une activité non agricole', async () => {
    const { data } = await buildLocalApp();
    const rule = data.weatherRules[0];
    expect(WeatherRuleSchema.safeParse(rule).success).toBe(true);
    for (const activity of SIX_NON_AGRICULTURAL) {
      expect(WeatherRuleSchema.safeParse({ ...rule, activity }).success, activity).toBe(false);
    }
  });

  it('les suggestions météo ignorent les tâches non agricoles', async () => {
    const { data } = await buildLocalApp();
    const entry = data.weatherDemo.find((e) => e.farmId === FARM_HT && e.landId === null);
    if (!entry) throw new Error('fixture');
    const snapshot = materializeDemoSnapshot(
      entry,
      { latitude: '-18.77', longitude: '47.53', timezone: 'Indian/Antananarivo' },
      FIXED_NOW,
    );
    const rules = data.weatherRules.filter((r) => r.farmId === FARM_HT);
    const tasks = data.tasks.filter((t) => t.farmId === FARM_HT);
    const extra = SIX_NON_AGRICULTURAL.map<Task>((activity, index) => ({
      ...baseTask,
      id: `00000000-0000-4000-8000-00000000092${index}`,
      activity,
    })) as Task[];

    const evaluate = (input: Task[]) =>
      evaluateWeatherRules({ farmId: FARM_HT, rules, snapshot, tasks: input, now: FIXED_NOW });
    const before = evaluate(tasks);
    expect(before.length).toBeGreaterThan(0);
    expect(evaluate([...tasks, ...extra])).toEqual(before);
    expect(before.every((s) => ActivitySchema.safeParse(s.activity).success)).toBe(true);
  });

  it('l’API météo reste inchangée avec des tâches non agricoles ouvertes', async () => {
    const options = { userId: ADMIN_A };
    const reference = await buildLocalApp();
    const mutated = await buildLocalApp({
      mutate: (data) => ({
        ...data,
        tasks: [
          ...data.tasks,
          ...SIX_NON_AGRICULTURAL.map((activity, index) => ({
            ...baseTask,
            id: `00000000-0000-4000-8000-00000000093${index}`,
            activity,
          })),
        ] as Task[],
      }),
      weather: (data) => demoWeatherProvider(data.weatherDemo),
    });
    const read = async (app: typeof reference.app) =>
      body(await call(app, farmPath(FARM_HT, 'weather'), options));
    expect(await read(mutated.app)).toEqual(await read(reference.app));
  });
});
