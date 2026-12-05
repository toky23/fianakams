import { readFile } from 'node:fs/promises';
import { Ajv2020 } from 'ajv/dist/2020.js';
import addFormatsModule from 'ajv-formats';
import { parse } from 'yaml';
import { beforeAll, describe, expect, it } from 'vitest';
import { TASK_NOTES_MAX_LENGTH, TaskSchema, type Task } from '../src/modules/tasks/model.js';
import {
  ADMIN_A,
  EMPLOYEE_HT,
  FARM_CE,
  FARM_HT,
  MANAGER_HT_CE,
  MEMBER_A,
  body,
  buildLocalApp,
  call,
  farmPath,
} from './helpers.js';

// Toutes les données de ce fichier sont fictives.

const baseTask = {
  id: '00000000-0000-4000-8000-000000000951',
  organizationId: '00000000-0000-4000-8000-000000000001',
  farmId: FARM_HT,
  activity: null,
  title: 'Tâche fictive',
  assigneeUserId: '00000000-0000-4000-8000-000000000103',
  localDate: '2026-11-03',
  priority: 'normal' as const,
  status: 'todo' as const,
};

const MULTILINE = 'Première ligne\nDeuxième ligne\n\n  Quatrième ligne indentée ';
const EMOJI = '\u{1F331}'; // 1 point de code, 2 unités UTF-16

interface OpenApiDocument {
  components: { schemas: Record<string, { required?: string[]; properties?: Record<string, unknown> }> };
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

const tsAccepts = (task: unknown): boolean => TaskSchema.safeParse(task).success;

const CASES: Array<[string, unknown, boolean]> = [
  ['texte simple', 'Prévenir le responsable en cas de doute.', true],
  ['texte multiligne', MULTILINE, true],
  ['chaîne vide (texte facultatif, sans règle ajoutée)', '', true],
  ['2000 caractères', 'a'.repeat(2000), true],
  ['2001 caractères', 'a'.repeat(2001), false],
  ['2000 émojis (4000 unités UTF-16)', EMOJI.repeat(2000), true],
  ['2001 émojis', EMOJI.repeat(2001), false],
  ['1999 lettres et un émoji', `${'a'.repeat(1999)}${EMOJI}`, true],
  ['2000 lettres et un émoji', `${'a'.repeat(2000)}${EMOJI}`, false],
  ['null', null, false],
  ['nombre', 42, false],
  ['booléen', true, false],
  ['tableau', ['a'], false],
  ['objet', { a: 1 }, false],
];

describe('notes des tâches : validation TypeScript', () => {
  it('reste compatible avec le champ absent des anciennes réponses', () => {
    const parsed = TaskSchema.parse(baseTask);
    expect('notes' in parsed).toBe(false);
    expect(parsed.notes).toBeUndefined();
  });

  it('lit un texte valide tel quel, sans le réécrire', () => {
    expect(TaskSchema.parse({ ...baseTask, notes: MULTILINE }).notes).toBe(MULTILINE);
    expect(TASK_NOTES_MAX_LENGTH).toBe(2000);
  });

  it.each(CASES)('%s', (_name, notes, expected) => {
    expect(tsAccepts({ ...baseTask, notes })).toBe(expected);
  });

  it('reste strict sur les autres champs', () => {
    const task = { ...baseTask, notes: 'ok' };
    expect(tsAccepts(task)).toBe(true);
    expect(tsAccepts({ ...task, extra: 1 })).toBe(false);
    expect(tsAccepts({ ...task, instructions: 'x' })).toBe(false);
    expect(tsAccepts({ ...task, title: '' })).toBe(false);
    expect(tsAccepts({ ...task, status: 'inconnu' })).toBe(false);
  });
});

describe('notes des tâches : contrat OpenAPI et parité TypeScript', () => {
  it('ne déclare notes que dans le schéma Task, facultatif, maxLength 2000', () => {
    const task = contract.components.schemas.Task;
    expect(task?.properties?.notes).toMatchObject({ type: 'string', maxLength: 2000 });
    expect(task?.required).toEqual([
      'id',
      'organizationId',
      'farmId',
      'activity',
      'title',
      'assigneeUserId',
      'localDate',
      'priority',
      'status',
    ]);
    expect(task?.properties).not.toHaveProperty('instructions');
    const withNotes = Object.entries(contract.components.schemas)
      .filter(([, schema]) => schema.properties && 'notes' in schema.properties)
      .map(([name]) => name);
    expect(withNotes).toEqual(['Task']);
  });

  it('accepte le champ absent', () => {
    expect(contractAccepts('Task', baseTask)).toBe(true);
  });

  it.each(CASES)('même verdict que TaskSchema : %s', (_name, notes, expected) => {
    expect(contractAccepts('Task', { ...baseTask, notes })).toBe(expected);
    expect(contractAccepts('Task', { ...baseTask, notes })).toBe(tsAccepts({ ...baseTask, notes }));
  });

  it('reste strict : champ inconnu refusé, enveloppe de page inchangée', () => {
    expect(contractAccepts('Task', { ...baseTask, notes: 'ok', extra: 1 })).toBe(false);
    expect(contractAccepts('Task', { ...baseTask, notes: 'ok', instructions: 'x' })).toBe(false);
    expect(contractAccepts('TaskPage', { items: [{ ...baseTask, notes: 'ok' }], nextCursor: null })).toBe(
      true,
    );
    expect(
      contractAccepts('TaskPage', { items: [{ ...baseTask, notes: 'a'.repeat(2001) }], nextCursor: null }),
    ).toBe(false);
  });
});

describe('notes des tâches : liste des tâches', () => {
  const EMPLOYEE_NOTE = 'Note fictive de la tâche de l’employé.';
  const OTHER_NOTE = 'Note fictive d’une tâche d’autrui.';
  const ownTask = {
    ...baseTask,
    id: '00000000-0000-4000-8000-000000000952',
    assigneeUserId: EMPLOYEE_HT,
    localDate: '2026-11-04',
    notes: EMPLOYEE_NOTE,
  } as Task;
  const othersTask = {
    ...baseTask,
    id: '00000000-0000-4000-8000-000000000953',
    assigneeUserId: MANAGER_HT_CE,
    localDate: '2026-11-05',
    notes: OTHER_NOTE,
  } as Task;
  const withoutNotes = { ...baseTask, id: '00000000-0000-4000-8000-000000000955' } as Task;
  const otherFarm = {
    ...baseTask,
    id: '00000000-0000-4000-8000-000000000954',
    farmId: FARM_CE,
    notes: 'Note fictive de la ferme CE.',
  } as Task;

  type Row = Record<string, unknown>;
  const build = () =>
    buildLocalApp({
      mutate: (data) => ({ ...data, tasks: [...data.tasks, ownTask, othersTask, withoutNotes, otherFarm] }),
    });
  const list = async (app: Awaited<ReturnType<typeof build>>['app'], userId: string, query = {}) => {
    const response = await call(app, farmPath(FARM_HT, 'tasks'), { userId, query });
    return { response, page: body<{ items: Row[]; nextCursor: string | null }>(response) };
  };
  const row = (items: Row[], id: string) => items.find((t) => t.id === id);

  it('employé : ses notes sont visibles, la clé est absente pour la tâche d’autrui, les deux lignes restent', async () => {
    const { app } = await build();
    const { response, page } = await list(app, EMPLOYEE_HT);
    expect(response.status).toBe(200);
    const own = row(page.items, ownTask.id);
    const others = row(page.items, othersTask.id);
    expect(own?.notes).toBe(EMPLOYEE_NOTE);
    expect(others).toBeDefined();
    expect('notes' in (others ?? {})).toBe(false);
    expect(JSON.stringify(page)).not.toContain(OTHER_NOTE);
    // Aucun autre champ n'est masqué : la ligne d'autrui est exactement l'objet stocké sans `notes`.
    const expectedOthers = Object.fromEntries(Object.entries(othersTask).filter(([key]) => key !== 'notes'));
    expect(others).toEqual(expectedOthers);
    expect(contractAccepts('TaskPage', page)).toBe(true);
  });

  it('responsable de ferme (rôle manager) et administrateur (farms.all) voient les deux notes', async () => {
    const { app } = await build();
    for (const userId of [MANAGER_HT_CE, ADMIN_A]) {
      const { page } = await list(app, userId);
      expect(row(page.items, ownTask.id)?.notes, userId).toBe(EMPLOYEE_NOTE);
      expect(row(page.items, othersTask.id)?.notes, userId).toBe(OTHER_NOTE);
      expect('notes' in (row(page.items, withoutNotes.id) ?? {}), userId).toBe(false);
      expect(contractAccepts('TaskPage', page)).toBe(true);
    }
  });

  it('lecteur non responsable et non assigné : lignes présentes, aucune clé notes', async () => {
    const { app } = await build();
    const { page } = await list(app, MEMBER_A);
    expect(row(page.items, ownTask.id)).toBeDefined();
    expect(row(page.items, othersTask.id)).toBeDefined();
    expect(page.items.some((t) => 'notes' in t)).toBe(false);
    expect(JSON.stringify(page)).not.toContain('Note fictive');
  });

  it('liste, ordre et pagination identiques pour tous les rôles et à la liste du dépôt', async () => {
    const { app, data } = await build();
    const expectedIds = data.tasks
      .filter((t) => t.farmId === FARM_HT)
      .sort((a, b) => a.localDate.localeCompare(b.localDate) || a.id.localeCompare(b.id))
      .map((t) => t.id);
    for (const userId of [EMPLOYEE_HT, MANAGER_HT_CE, ADMIN_A, MEMBER_A]) {
      const { page } = await list(app, userId);
      expect(
        page.items.map((t) => t.id),
        userId,
      ).toEqual(expectedIds);
      const seen: string[] = [];
      let cursor: string | null = null;
      do {
        const next: { page: { items: Row[]; nextCursor: string | null } } = await list(
          app,
          userId,
          cursor ? { limit: '1', cursor } : { limit: '1' },
        );
        seen.push(...next.page.items.map((t) => t.id as string));
        cursor = next.page.nextCursor;
      } while (cursor);
      expect(seen, userId).toEqual(expectedIds);
    }
  });

  it('une page contenant une tâche d’autrui n’expose pas sa note, quelle que soit la taille de page', async () => {
    const { app } = await build();
    const { page } = await list(app, EMPLOYEE_HT, { limit: '2' });
    expect(JSON.stringify(page)).not.toContain(OTHER_NOTE);
  });

  it('ne mute pas les objets du dépôt', async () => {
    const { app, data } = await build();
    const snapshot = structuredClone(data.tasks);
    await list(app, EMPLOYEE_HT);
    await list(app, MEMBER_A);
    expect(data.tasks).toEqual(snapshot);
    expect(othersTask.notes).toBe(OTHER_NOTE);
    expect(data.tasks.find((t) => t.id === othersTask.id)?.notes).toBe(OTHER_NOTE);
  });

  it('accès anonyme et hors ferme inchangés, sans aucune note', async () => {
    const { app } = await build();
    const reference = await buildLocalApp();
    const denied = await call(app, farmPath(FARM_CE, 'tasks'), { userId: EMPLOYEE_HT });
    const deniedReference = await call(reference.app, farmPath(FARM_CE, 'tasks'), { userId: EMPLOYEE_HT });
    expect(denied.status).toBe(404);
    expect(denied).toEqual(deniedReference);
    expect(JSON.stringify(denied.body)).not.toContain('Note fictive');

    const anonymous = await call(app, farmPath(FARM_HT, 'tasks'));
    const anonymousReference = await call(reference.app, farmPath(FARM_HT, 'tasks'));
    expect(anonymous.status).toBe(401);
    expect(anonymous).toEqual(anonymousReference);
    expect(JSON.stringify(anonymous.body)).not.toContain('Note fictive');

    const { page } = await list(app, EMPLOYEE_HT);
    expect(page.items.map((t) => t.id)).not.toContain(otherFarm.id);
    expect(JSON.stringify(page)).not.toContain('Note fictive de la ferme CE');
  });

  it('n’ajoute ni écriture ni route : les mutations restent introuvables', async () => {
    const { app } = await build();
    for (const method of ['POST', 'PUT', 'PATCH', 'DELETE']) {
      const response = await call(app, farmPath(FARM_HT, 'tasks'), { userId: ADMIN_A, method });
      expect(response.status, method).toBe(404);
    }
  });
});
