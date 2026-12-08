import { describe, expect, it } from 'vitest';
import {
  createFixtureRepositories,
  loadFixtures,
  type FixtureData,
} from '../src/adapters/memory/fixtures.js';
import { createMemoryTaskRecurrenceRepository } from '../src/adapters/memory/task-recurrence.js';
import { TaskSchema, type Task } from '../src/modules/tasks/model.js';
import {
  MAX_HORIZON_DAYS,
  TaskSeriesSchema,
  occurrenceId,
  type TaskSeries,
} from '../src/modules/tasks/recurrence.js';
import {
  createTaskRecurrenceService,
  type TaskRecurrenceRepository,
} from '../src/modules/tasks/recurrence-service.js';
import { AppError } from '../src/shared/errors.js';
import {
  ADMIN_A,
  ADMIN_B,
  EMPLOYEE_HT,
  FARM_B,
  FARM_CE,
  FARM_HT,
  FARM_SO,
  MANAGER_HT_CE,
  MEMBER_A,
  ORG_A,
  ORG_B,
} from './helpers.js';

// Toutes les données de ce fichier sont fictives.

function makeSeries(overrides: Partial<TaskSeries> = {}): TaskSeries {
  return TaskSeriesSchema.parse({
    id: '00000000-0000-4000-8000-00000000e001',
    organizationId: ORG_A,
    farmId: FARM_HT,
    activity: 'crops',
    title: 'Relevé mensuel fictif de fin de mois',
    assigneeUserId: EMPLOYEE_HT,
    priority: 'normal',
    notes: 'Consigne fictive de série.',
    frequency: 'monthly',
    interval: 1,
    timezone: 'Indian/Antananarivo',
    startDate: '2026-01-31',
    ruleVersion: 1,
    ...overrides,
  });
}

async function setupFixtureAuth(mutate?: (data: FixtureData) => FixtureData) {
  const loaded = await loadFixtures();
  const data = mutate ? mutate(loaded) : loaded;
  const repos = createFixtureRepositories(data);
  return { organizations: repos.organizations, farms: repos.farms, data };
}

function createBarrier(parties: number): () => Promise<void> {
  let arrived = 0;
  let release!: () => void;
  const gate = new Promise<void>((resolve) => {
    release = resolve;
  });
  return async () => {
    arrived += 1;
    if (arrived >= parties) {
      release();
    }
    await gate;
  };
}

async function expectAppError(promise: Promise<unknown>, code: AppError['code'], status: number) {
  try {
    await promise;
    expect.unreachable(`Erreur ${code} (${status}) attendue.`);
  } catch (error) {
    expect(error).toBeInstanceOf(AppError);
    const appError = error as AppError;
    expect(appError.code).toBe(code);
    expect(appError.status).toBe(status);
  }
}

describe('service de récurrence : concurrence et conservation des données enregistrées', () => {
  it('deux lancements concurrents via le vrai service ne créent qu’une seule occurrence par ID stable', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const series = makeSeries({
      frequency: 'daily',
      interval: 1,
      startDate: '2026-02-01',
      endDate: '2026-02-02',
    });

    // Barrière par occurrence pour forcer les deux appels concurrents à se rencontrer juste avant l'écriture.
    const barriers = new Map<string, () => Promise<void>>();
    const recurrence = createMemoryTaskRecurrenceRepository({
      initialSeries: [series],
      beforeConditionalCreate: async (task) => {
        let wait = barriers.get(task.id);
        if (!wait) {
          wait = createBarrier(2);
          barriers.set(task.id, wait);
        }
        await wait();
      },
    });

    const service = createTaskRecurrenceService({ organizations, farms, recurrence });
    const input = {
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-01T06:00:00.000Z'),
      horizonDays: 5,
    };

    const [runA, runB] = await Promise.all([
      service.materializeForFarm(input),
      service.materializeForFarm(input),
    ]);

    const expectedIds = [
      occurrenceId(series.id, series.ruleVersion, '2026-02-01'),
      occurrenceId(series.id, series.ruleVersion, '2026-02-02'),
    ];

    expect(runA.created.length + runB.created.length).toBe(2);
    expect(runA.skippedIds.length + runB.skippedIds.length).toBe(2);
    expect(new Set([...runA.created.map((t) => t.id), ...runB.created.map((t) => t.id)])).toEqual(
      new Set(expectedIds),
    );
    expect(new Set([...runA.skippedIds, ...runB.skippedIds])).toEqual(new Set(expectedIds));

    const stored = await recurrence.listTasks(ORG_A, FARM_HT);
    expect(stored).toHaveLength(2);
    expect(stored.map((t) => t.id)).toEqual(expectedIds);
    expect(stored.map((t) => t.localDate)).toEqual(['2026-02-01', '2026-02-02']);
    for (const task of stored) {
      TaskSchema.parse(task);
    }
  });

  it('conserve intactes les données déjà enregistrées lors de lancements concurrents', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const series = makeSeries({
      frequency: 'monthly',
      interval: 1,
      startDate: '2026-01-31',
      title: 'Titre issu de la série',
      priority: 'low',
      notes: 'Note par défaut de la série',
    });

    const existingId = occurrenceId(series.id, series.ruleVersion, '2026-02-28');
    const alreadySavedTask: Task = TaskSchema.parse({
      id: existingId,
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'crops',
      title: 'Relevé déjà saisi sur le terrain',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-02-28',
      priority: 'high',
      status: 'done',
      notes: 'Compte rendu fictif déjà validé, à ne jamais écraser.',
    });

    const waitAtWrite = createBarrier(2);
    const recurrence = createMemoryTaskRecurrenceRepository({
      initialSeries: [series],
      initialTasks: [alreadySavedTask],
      beforeConditionalCreate: async (task) => {
        if (task.id === existingId) {
          await waitAtWrite();
        }
      },
    });

    const service = createTaskRecurrenceService({ organizations, farms, recurrence });
    const input = {
      actor: { userId: ADMIN_A },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-28T06:00:00.000Z'),
      horizonDays: 31,
    };

    const [runA, runB] = await Promise.all([
      service.materializeForFarm(input),
      service.materializeForFarm(input),
    ]);

    const marchId = occurrenceId(series.id, series.ruleVersion, '2026-03-31');

    // L'occurrence déjà enregistrée est ignorée par les deux lancements concurrents.
    expect(runA.skippedIds).toContain(existingId);
    expect(runB.skippedIds).toContain(existingId);
    // L'occurrence de mars n'est créée qu'une seule fois.
    expect(runA.created.length + runB.created.length).toBe(1);
    expect([...runA.created, ...runB.created].map((t) => t.id)).toEqual([marchId]);

    const stored = await recurrence.listTasks(ORG_A, FARM_HT);
    expect(stored).toHaveLength(2);
    const febStored = stored.find((t) => t.id === existingId);
    expect(febStored).toEqual(alreadySavedTask);
    const marchStored = stored.find((t) => t.id === marchId);
    expect(marchStored?.localDate).toBe('2026-03-31');
    expect(marchStored?.status).toBe('todo');
  });
});

describe('service de récurrence : parcours mois court puis mars', () => {
  it('année normale (2026) : matérialise le 28 février puis revient au 31 mars sans doublon ni dérive', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const series = makeSeries({ startDate: '2026-01-31' });
    const recurrence = createMemoryTaskRecurrenceRepository({ initialSeries: [series] });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });

    // Passage en début février : matérialise le 28 février.
    const febRun = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(febRun.created.map((t) => t.localDate)).toEqual(['2026-02-28']);
    expect(febRun.skippedIds).toEqual([]);

    // Reprise le 28 février : le 28 février existe déjà, le 31 mars est encore hors horizon 30 jours.
    const lateFebRun = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-28T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(lateFebRun.created).toEqual([]);
    expect(lateFebRun.skippedIds).toEqual([occurrenceId(series.id, 1, '2026-02-28')]);

    // Passage au 1er mars : l'ancre reste au 31, matérialise le 31 mars.
    const marchRun = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-03-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(marchRun.created.map((t) => t.localDate)).toEqual(['2026-03-31']);
    expect(marchRun.created[0]?.id).toBe(occurrenceId(series.id, 1, '2026-03-31'));

    const stored = await recurrence.listTasks(ORG_A, FARM_HT);
    expect(stored.map((t) => t.localDate)).toEqual(['2026-02-28', '2026-03-31']);
    expect(stored.map((t) => t.id)).toEqual([
      occurrenceId(series.id, 1, '2026-02-28'),
      occurrenceId(series.id, 1, '2026-03-31'),
    ]);
  });

  it('année bissextile (2028) : matérialise le 29 février puis revient au 31 mars', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const series = makeSeries({ startDate: '2028-01-31' });
    const recurrence = createMemoryTaskRecurrenceRepository({ initialSeries: [series] });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });

    const febRun = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2028-02-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(febRun.created.map((t) => t.localDate)).toEqual(['2028-02-29']);

    const marchRun = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2028-03-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(marchRun.created.map((t) => t.localDate)).toEqual(['2028-03-31']);

    const stored = await recurrence.listTasks(ORG_A, FARM_HT);
    expect(stored.map((t) => t.localDate)).toEqual(['2028-02-29', '2028-03-31']);
  });
});

describe('service de récurrence : isolement organisation/ferme et autorisations', () => {
  it('isole strictement la matérialisation par organisation et par ferme', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const seriesHt = makeSeries({
      id: '00000000-0000-4000-8000-00000000e101',
      organizationId: ORG_A,
      farmId: FARM_HT,
    });
    const seriesCe = makeSeries({
      id: '00000000-0000-4000-8000-00000000e102',
      organizationId: ORG_A,
      farmId: FARM_CE,
    });
    const seriesOrgB = makeSeries({
      id: '00000000-0000-4000-8000-00000000e103',
      organizationId: ORG_B,
      farmId: FARM_B,
      assigneeUserId: ADMIN_B,
    });

    const recurrence = createMemoryTaskRecurrenceRepository({
      initialSeries: [seriesHt, seriesCe, seriesOrgB],
    });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });

    const resHt = await service.materializeForFarm({
      actor: { userId: MANAGER_HT_CE },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(resHt.seriesCount).toBe(1);
    expect(resHt.created).toHaveLength(1);
    expect(await recurrence.listTasks(ORG_A, FARM_HT)).toHaveLength(1);
    expect(await recurrence.listTasks(ORG_A, FARM_CE)).toEqual([]);
    expect(await recurrence.listTasks(ORG_B, FARM_B)).toEqual([]);

    const resOrgB = await service.materializeForFarm({
      actor: { userId: ADMIN_B },
      organizationId: ORG_B,
      farmId: FARM_B,
      now: new Date('2026-02-01T06:00:00.000Z'),
      horizonDays: 30,
    });
    expect(resOrgB.seriesCount).toBe(1);
    expect(resOrgB.created).toHaveLength(1);
    expect(await recurrence.listTasks(ORG_B, FARM_B)).toHaveLength(1);
    expect(await recurrence.listTasks(ORG_A, FARM_HT)).toHaveLength(1);
    expect(await recurrence.listTasks(ORG_A, FARM_CE)).toEqual([]);
  });

  it('applique les règles d’autorisation sans contournement implicite', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const recurrence = createMemoryTaskRecurrenceRepository({ initialSeries: [makeSeries()] });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });
    const now = new Date('2026-02-01T06:00:00.000Z');

    // Acteur absent ou vide : 401 UNAUTHENTICATED.
    await expectAppError(
      service.materializeForFarm({ actor: null, organizationId: ORG_A, farmId: FARM_HT, now }),
      'UNAUTHENTICATED',
      401,
    );
    await expectAppError(
      service.materializeForFarm({ actor: { userId: '   ' }, organizationId: ORG_A, farmId: FARM_HT, now }),
      'UNAUTHENTICATED',
      401,
    );

    // Employé (worker) et membre familial (viewer) sur FARM_HT : 403 FORBIDDEN.
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: EMPLOYEE_HT },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'FORBIDDEN',
      403,
    );
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: MEMBER_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'FORBIDDEN',
      403,
    );

    // Responsable non affecté à FARM_SO, ou accès inter-entreprises : 404 NOT_FOUND uniforme.
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: MANAGER_HT_CE },
        organizationId: ORG_A,
        farmId: FARM_SO,
        now,
      }),
      'NOT_FOUND',
      404,
    );
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_B },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'NOT_FOUND',
      404,
    );
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_B,
        farmId: FARM_B,
        now,
      }),
      'NOT_FOUND',
      404,
    );

    // Aucune tâche n'a été créée suite aux refus.
    expect(await recurrence.listTasks(ORG_A, FARM_HT)).toEqual([]);
  });

  it('refuse l’accès sur une ferme archivée ou une affectation révoquée', async () => {
    const { organizations, farms } = await setupFixtureAuth((data) => ({
      ...data,
      farms: data.farms.map((farm) => (farm.id === FARM_HT ? { ...farm, status: 'archived' } : farm)),
      farmAssignments: data.farmAssignments.map((assignment) =>
        assignment.farmId === FARM_CE ? { ...assignment, status: 'revoked' } : assignment,
      ),
    }));
    const recurrence = createMemoryTaskRecurrenceRepository({
      initialSeries: [
        makeSeries({ farmId: FARM_HT }),
        makeSeries({ id: '00000000-0000-4000-8000-00000000e109', farmId: FARM_CE }),
      ],
    });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });
    const now = new Date('2026-02-01T06:00:00.000Z');

    // Ferme archivée : refusée même pour l'administrateur.
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now,
      }),
      'NOT_FOUND',
      404,
    );

    // Affectation révoquée sur FARM_CE : refusée pour MANAGER_HT_CE.
    await expectAppError(
      service.materializeForFarm({
        actor: { userId: MANAGER_HT_CE },
        organizationId: ORG_A,
        farmId: FARM_CE,
        now,
      }),
      'NOT_FOUND',
      404,
    );
  });

  it('rejette une série hors périmètre renvoyée par un dépôt défaillant sans rien écrire', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    let createCalls = 0;
    const leakyRepo: TaskRecurrenceRepository = {
      async listSeries() {
        return [makeSeries({ organizationId: ORG_B, farmId: FARM_B })];
      },
      async listTasks() {
        return [];
      },
      async createTaskIfAbsent() {
        createCalls += 1;
        return 'created';
      },
    };

    const service = createTaskRecurrenceService({ organizations, farms, recurrence: leakyRepo });

    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('2026-02-01T06:00:00.000Z'),
      }),
      'BUSINESS_RULE_VIOLATION',
      422,
    );
    expect(createCalls).toBe(0);
  });
});

describe('service de récurrence : gestion des erreurs et cas limites', () => {
  it('rejette les identifiants, dates et horizons invalides', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const recurrence = createMemoryTaskRecurrenceRepository({ initialSeries: [makeSeries()] });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });
    const actor = { userId: ADMIN_A };
    const validNow = new Date('2026-02-01T06:00:00.000Z');

    await expectAppError(
      service.materializeForFarm({ actor, organizationId: 'not-a-uuid', farmId: FARM_HT, now: validNow }),
      'VALIDATION_FAILED',
      400,
    );
    await expectAppError(
      service.materializeForFarm({ actor, organizationId: ORG_A, farmId: 'not-a-uuid', now: validNow }),
      'VALIDATION_FAILED',
      400,
    );
    await expectAppError(
      service.materializeForFarm({
        actor,
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('invalid'),
      }),
      'VALIDATION_FAILED',
      400,
    );

    for (const badHorizon of [-1, 1.5, Number.NaN, MAX_HORIZON_DAYS + 1]) {
      await expectAppError(
        service.materializeForFarm({
          actor,
          organizationId: ORG_A,
          farmId: FARM_HT,
          now: validNow,
          horizonDays: badHorizon,
        }),
        'VALIDATION_FAILED',
        400,
      );
    }
  });

  it('convertit un débordement de date calendrier ou une série corrompue en erreur métier', async () => {
    const { organizations, farms } = await setupFixtureAuth();
    const latestSeries = makeSeries({ startDate: '9999-12-31' });
    const recurrence = createMemoryTaskRecurrenceRepository({ initialSeries: [latestSeries] });
    const service = createTaskRecurrenceService({ organizations, farms, recurrence });

    await expectAppError(
      service.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('9999-12-30T00:00:00.000Z'),
        horizonDays: 5,
      }),
      'BUSINESS_RULE_VIOLATION',
      422,
    );

    const corruptedRepo: TaskRecurrenceRepository = {
      async listSeries() {
        return [{ ...makeSeries(), timezone: '+03:00' } as unknown as TaskSeries];
      },
      async listTasks() {
        return [];
      },
      async createTaskIfAbsent() {
        return 'created';
      },
    };
    const serviceWithCorruptedRepo = createTaskRecurrenceService({
      organizations,
      farms,
      recurrence: corruptedRepo,
    });
    await expectAppError(
      serviceWithCorruptedRepo.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('2026-02-01T06:00:00.000Z'),
      }),
      'BUSINESS_RULE_VIOLATION',
      422,
    );
  });

  it('propage proprement les erreurs de persistance et gère une ferme sans série', async () => {
    const { organizations, farms } = await setupFixtureAuth();

    const emptyRepo = createMemoryTaskRecurrenceRepository();
    const emptyService = createTaskRecurrenceService({ organizations, farms, recurrence: emptyRepo });
    const emptyResult = await emptyService.materializeForFarm({
      actor: { userId: ADMIN_A },
      organizationId: ORG_A,
      farmId: FARM_HT,
      now: new Date('2026-02-01T06:00:00.000Z'),
    });
    expect(emptyResult).toEqual({
      organizationId: ORG_A,
      farmId: FARM_HT,
      seriesCount: 0,
      created: [],
      skippedIds: [],
    });

    const failingRepo: TaskRecurrenceRepository = {
      async listSeries() {
        return [makeSeries()];
      },
      async listTasks() {
        return [];
      },
      async createTaskIfAbsent() {
        throw new Error('Panne simulée de persistance');
      },
    };
    const failingService = createTaskRecurrenceService({ organizations, farms, recurrence: failingRepo });
    await expect(
      failingService.materializeForFarm({
        actor: { userId: ADMIN_A },
        organizationId: ORG_A,
        farmId: FARM_HT,
        now: new Date('2026-02-01T06:00:00.000Z'),
      }),
    ).rejects.toThrow('Panne simulée de persistance');
  });

  it('refuse les tâches initiales dupliquées dans l’adaptateur mémoire', () => {
    const task: Task = TaskSchema.parse({
      id: '00000000-0000-4000-8000-00000000e999',
      organizationId: ORG_A,
      farmId: FARM_HT,
      activity: 'crops',
      title: 'Tâche fictive initiale',
      assigneeUserId: EMPLOYEE_HT,
      localDate: '2026-02-28',
      priority: 'normal',
      status: 'todo',
    });

    expect(() =>
      createMemoryTaskRecurrenceRepository({
        initialTasks: [task, task],
      }),
    ).toThrow(/dupliquée/i);
  });
});
