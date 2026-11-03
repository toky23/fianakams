import { jsonResponse } from '../../shared/http.js';
import type { Route } from '../../shared/router.js';
import type { RuntimeMode } from '../../app.js';

export function systemRoutes(options: { mode: RuntimeMode; version: string; now: () => Date }): Route[] {
  return [
    {
      method: 'GET',
      path: '/v1/health',
      auth: false,
      async handler({ request }) {
        return jsonResponse(
          200,
          { status: 'ok', mode: options.mode, version: options.version, time: options.now().toISOString() },
          request.requestId,
        );
      },
    },
  ];
}
