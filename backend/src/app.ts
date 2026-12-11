import type { AcquisitionsRepository } from './modules/acquisitions/model.js';
import { acquisitionRoutes } from './modules/acquisitions/routes.js';
import { cropsRoutes } from './modules/crops/routes.js';
import type { FarmsRepository } from './modules/farms/model.js';
import type { FinanceLedgerRepository } from './modules/finance/ledger.js';
import { farmsRoutes } from './modules/farms/routes.js';
import type { CropsRepository } from './modules/crops/model.js';
import { livestockRoutes } from './modules/livestock/routes.js';
import type { LivestockRepository } from './modules/livestock/model.js';
import { notificationsRoutes } from './modules/notifications/routes.js';
import type { NotificationsRepository } from './modules/notifications/model.js';
import { organizationRoutes } from './modules/organization/routes.js';
import type { OrganizationRepository } from './modules/organization/model.js';
import { systemRoutes } from './modules/system/routes.js';
import { unavailableAttachmentStorage, type AttachmentStorage } from './modules/tasks/attachment-storage.js';
import { tasksRoutes } from './modules/tasks/routes.js';
import type { TasksRepository } from './modules/tasks/model.js';
import type { TaskIssuesRepository } from './modules/tasks/issue-model.js';
import type { TaskReportsRepository } from './modules/tasks/report-model.js';
import type { WeatherRulesRepository } from './modules/weather/model.js';
import type { WeatherProvider } from './modules/weather/provider.js';
import { weatherRoutes } from './modules/weather/routes.js';
import { AppError, errors } from './shared/errors.js';
import { errorResponse, type HttpRequest, type HttpResponse } from './shared/http.js';
import type { Logger } from './shared/logger.js';
import { matchRoute, type Route } from './shared/router.js';

export type RuntimeMode = 'local' | 'aws';

export const API_VERSION = '0.0.1';

export interface Repositories {
  readonly organizations: OrganizationRepository;
  readonly farms: FarmsRepository;
  readonly crops: CropsRepository;
  readonly livestock: LivestockRepository;
  readonly tasks: TasksRepository;
  readonly taskReports: TaskReportsRepository;
  readonly taskIssues?: TaskIssuesRepository | undefined;
  readonly notifications: NotificationsRepository;
  readonly weatherRules: WeatherRulesRepository;
  readonly acquisitions: AcquisitionsRepository;
  readonly ledger: FinanceLedgerRepository;
}

export interface AppDependencies {
  readonly mode: RuntimeMode;
  readonly repositories: Repositories;
  readonly weather: WeatherProvider;
  readonly attachments?: AttachmentStorage;
  readonly logger: Logger;
  readonly now?: () => Date;
}

export interface App {
  readonly routes: readonly Route[];
  handle(request: HttpRequest): Promise<HttpResponse>;
}

export function createApp(deps: AppDependencies): App {
  const now = deps.now ?? (() => new Date());
  const {
    organizations,
    farms,
    crops,
    livestock,
    tasks,
    taskReports,
    taskIssues,
    notifications,
    weatherRules,
    acquisitions,
    ledger,
  } = deps.repositories;
  const routes: Route[] = [
    ...systemRoutes({ mode: deps.mode, version: API_VERSION, now }),
    ...organizationRoutes(organizations),
    ...farmsRoutes({ organizations, farms, crops, livestock, tasks }),
    ...cropsRoutes(organizations, farms, crops),
    ...livestockRoutes(organizations, farms, livestock),
    ...tasksRoutes(
      organizations,
      farms,
      tasks,
      taskReports,
      now,
      deps.attachments ?? unavailableAttachmentStorage,
      taskIssues,
      notifications,
    ),
    ...weatherRoutes({ organizations, farms, tasks, rules: weatherRules, provider: deps.weather, now }),
    ...acquisitionRoutes({ organizations, farms, acquisitions, ledger, now }),
    ...notificationsRoutes(organizations, farms, notifications),
  ];

  async function handle(request: HttpRequest): Promise<HttpResponse> {
    const startedAt = Date.now();
    const match = matchRoute(routes, request.method, request.path);
    let response: HttpResponse;
    try {
      if (!match) {
        response = errorResponse(errors.notFound(), request.requestId);
      } else if (match.route.auth) {
        if (!request.identity) throw errors.unauthenticated();
        response = await match.route.handler({
          request,
          params: match.params,
          identity: request.identity,
        });
      } else {
        response = await match.route.handler({
          request,
          params: match.params,
          identity: request.identity,
        });
      }
    } catch (error) {
      if (error instanceof AppError) {
        response = errorResponse(error, request.requestId);
      } else {
        deps.logger.log('error', 'request.unhandled_error', {
          requestId: request.requestId,
          errorName: error instanceof Error ? error.name : typeof error,
        });
        response = errorResponse(errors.internal(), request.requestId);
      }
    }
    deps.logger.log('info', 'request.completed', {
      requestId: request.requestId,
      method: request.method,
      route: match?.route.path ?? 'unmatched',
      status: response.status,
      durationMs: Date.now() - startedAt,
    });
    return response;
  }

  return { routes, handle };
}
