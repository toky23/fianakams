import { z } from 'zod';
import { errors } from './errors.js';
import { parseOrThrow } from './validation.js';

const PageQuerySchema = z.object({
  limit: z.coerce
    .number({ error: 'Doit être un entier.' })
    .int('Doit être un entier.')
    .min(1, 'Minimum 1.')
    .max(100, 'Maximum 100.')
    .default(50),
  cursor: z.string().max(512, 'Curseur trop long.').optional(),
});

export interface PageQuery {
  readonly limit: number;
  readonly offset: number;
}

export interface Page<T> {
  readonly items: T[];
  readonly nextCursor: string | null;
}

const CursorSchema = z.object({ v: z.literal(1), o: z.number().int().min(0) });

function encodeCursor(offset: number): string {
  return Buffer.from(JSON.stringify({ v: 1, o: offset }), 'utf8').toString('base64url');
}

function decodeCursor(cursor: string): number {
  try {
    const decoded: unknown = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
    return CursorSchema.parse(decoded).o;
  } catch {
    throw errors.validation({ cursor: ['Curseur invalide ou expiré.'] });
  }
}

export function parsePageQuery(query: Readonly<Record<string, string | undefined>>): PageQuery {
  const parsed = parseOrThrow(PageQuerySchema, { limit: query.limit, cursor: query.cursor });
  return {
    limit: parsed.limit,
    offset: parsed.cursor === undefined ? 0 : decodeCursor(parsed.cursor),
  };
}

/** Pagination en mémoire ; les éléments doivent déjà être dans un ordre stable. */
export function paginate<T>(items: readonly T[], page: PageQuery): Page<T> {
  const slice = items.slice(page.offset, page.offset + page.limit);
  const nextOffset = page.offset + slice.length;
  return {
    items: slice,
    nextCursor: nextOffset < items.length ? encodeCursor(nextOffset) : null,
  };
}
