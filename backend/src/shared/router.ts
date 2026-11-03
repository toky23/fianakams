import type { HttpRequest, HttpResponse, Identity } from './http.js';

export type HttpMethod = 'GET' | 'POST' | 'PATCH' | 'DELETE';

export interface RouteContext<TAuth extends boolean> {
  readonly request: HttpRequest;
  readonly params: Readonly<Record<string, string>>;
  readonly identity: TAuth extends true ? Identity : Identity | null;
}

export type Route =
  | {
      readonly method: HttpMethod;
      readonly path: string;
      readonly auth: true;
      readonly handler: (ctx: RouteContext<true>) => Promise<HttpResponse>;
    }
  | {
      readonly method: HttpMethod;
      readonly path: string;
      readonly auth: false;
      readonly handler: (ctx: RouteContext<false>) => Promise<HttpResponse>;
    };

export interface RouteMatch {
  readonly route: Route;
  readonly params: Record<string, string>;
}

function splitPath(path: string): string[] {
  return path.split('/').filter((segment) => segment.length > 0);
}

export function matchRoute(routes: readonly Route[], method: string, path: string): RouteMatch | null {
  const actual = splitPath(path);
  for (const route of routes) {
    if (route.method !== method) continue;
    const expected = splitPath(route.path);
    if (expected.length !== actual.length) continue;
    const params: Record<string, string> = {};
    let matches = true;
    for (let i = 0; i < expected.length; i += 1) {
      const pattern = expected[i] as string;
      const value = actual[i] as string;
      if (pattern.startsWith('{') && pattern.endsWith('}')) {
        params[pattern.slice(1, -1)] = decodeURIComponent(value);
      } else if (pattern !== value) {
        matches = false;
        break;
      }
    }
    if (matches) return { route, params };
  }
  return null;
}
