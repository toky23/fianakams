import { errors } from '../../shared/errors.js';
import type { Identity } from '../../shared/http.js';
import { FarmParamsSchema } from '../../shared/schemas.js';
import { parseOrThrow } from '../../shared/validation.js';
import { canManageFarm, requireFarmAccess } from '../farms/access.js';
import type { FarmsRepository } from '../farms/model.js';
import type { OrganizationRepository } from '../organization/model.js';
import { TaskSchema, type Task, type TasksRepository } from './model.js';
import {
  MAX_HORIZON_DAYS,
  TaskSeriesSchema,
  materializeSeriesOccurrences,
  type TaskSeries,
} from './recurrence.js';

export type ConditionalCreateResult = 'created' | 'already_exists';

/**
 * Port de persistance pour la matérialisation des tâches récurrentes.
 * En mode connecté, `createTaskIfAbsent` devra s'appuyer sur une écriture atomique conditionnelle
 * DynamoDB (ex. `attribute_not_exists`) sur l'identifiant stable d'occurrence.
 */
export interface TaskRecurrenceRepository extends TasksRepository {
  /** Séries récurrentes d'une ferme, isolées par entreprise et ferme. */
  listSeries(organizationId: string, farmId: string): Promise<TaskSeries[]>;
  /**
   * Crée une occurrence de manière atomique et conditionnelle sur son identifiant stable.
   * Retourne `'already_exists'` sans modifier ni écraser la tâche déjà enregistrée.
   */
  createTaskIfAbsent(task: Task): Promise<ConditionalCreateResult>;
}

export interface TaskRecurrenceServiceDeps {
  readonly organizations: OrganizationRepository;
  readonly farms: FarmsRepository;
  readonly recurrence: TaskRecurrenceRepository;
}

export interface MaterializeFarmInput {
  /** Acteur authentifié ; obligatoire, sans contournement implicite. */
  readonly actor: Identity | null;
  readonly organizationId: string;
  readonly farmId: string;
  readonly now: Date;
  readonly horizonDays?: number;
}

export interface MaterializeFarmResult {
  readonly organizationId: string;
  readonly farmId: string;
  readonly seriesCount: number;
  readonly created: readonly Task[];
  readonly skippedIds: readonly string[];
}

export interface TaskRecurrenceService {
  materializeForFarm(input: MaterializeFarmInput): Promise<MaterializeFarmResult>;
}

const DEFAULT_HORIZON_DAYS = 30;

export function createTaskRecurrenceService(deps: TaskRecurrenceServiceDeps): TaskRecurrenceService {
  return {
    async materializeForFarm(input: MaterializeFarmInput): Promise<MaterializeFarmResult> {
      if (!input.actor || input.actor.userId.trim().length === 0) {
        throw errors.unauthenticated();
      }

      const { organizationId, farmId } = parseOrThrow(FarmParamsSchema, {
        organizationId: input.organizationId,
        farmId: input.farmId,
      });

      if (!(input.now instanceof Date) || Number.isNaN(input.now.getTime())) {
        throw errors.validation({ now: ['Instant courant invalide.'] });
      }

      const horizonDays = input.horizonDays ?? DEFAULT_HORIZON_DAYS;
      if (
        !Number.isFinite(horizonDays) ||
        !Number.isInteger(horizonDays) ||
        horizonDays < 0 ||
        horizonDays > MAX_HORIZON_DAYS
      ) {
        throw errors.validation({
          horizonDays: [`Horizon invalide (entier entre 0 et ${MAX_HORIZON_DAYS} attendu).`],
        });
      }

      const { access } = await requireFarmAccess(
        deps.organizations,
        deps.farms,
        input.actor,
        organizationId,
        farmId,
      );
      if (!canManageFarm(access)) {
        throw errors.forbidden(
          'Seuls les responsables de cette ferme peuvent matérialiser ses tâches récurrentes.',
        );
      }

      const rawSeries = await deps.recurrence.listSeries(organizationId, farmId);
      const validatedSeries: TaskSeries[] = [];
      for (const candidateSeries of rawSeries) {
        const parsed = TaskSeriesSchema.safeParse(candidateSeries);
        if (!parsed.success) {
          throw errors.businessRule('Série récurrente invalide en persistance.');
        }
        if (parsed.data.organizationId !== organizationId || parsed.data.farmId !== farmId) {
          throw errors.businessRule('Isolement entreprise/ferme violé pour une série récurrente.');
        }
        validatedSeries.push(parsed.data);
      }

      const created: Task[] = [];
      const skippedIds: string[] = [];

      for (const series of validatedSeries) {
        let candidates: Task[];
        try {
          candidates = materializeSeriesOccurrences(series, {
            now: input.now,
            horizonDays,
          });
        } catch (error) {
          if (error instanceof RangeError) {
            throw errors.businessRule(error.message);
          }
          throw error;
        }

        for (const candidate of candidates) {
          const validatedTask = TaskSchema.parse(candidate);
          const outcome = await deps.recurrence.createTaskIfAbsent(validatedTask);
          if (outcome === 'created') {
            created.push(validatedTask);
          } else {
            skippedIds.push(validatedTask.id);
          }
        }
      }

      return {
        organizationId,
        farmId,
        seriesCount: validatedSeries.length,
        created,
        skippedIds,
      };
    },
  };
}
