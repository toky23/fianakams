export type ErrorCode =
  | 'VALIDATION_FAILED'
  | 'UNAUTHENTICATED'
  | 'FORBIDDEN'
  | 'NOT_FOUND'
  | 'CONFLICT'
  | 'BUSINESS_RULE_VIOLATION'
  | 'RATE_LIMITED'
  | 'INTERNAL_ERROR'
  | 'NOT_IMPLEMENTED';

const STATUS_BY_CODE: Record<ErrorCode, number> = {
  VALIDATION_FAILED: 400,
  UNAUTHENTICATED: 401,
  FORBIDDEN: 403,
  NOT_FOUND: 404,
  CONFLICT: 409,
  BUSINESS_RULE_VIOLATION: 422,
  RATE_LIMITED: 429,
  INTERNAL_ERROR: 500,
  NOT_IMPLEMENTED: 501,
};

export type FieldErrors = Record<string, string[]>;

export class AppError extends Error {
  readonly code: ErrorCode;
  readonly fieldErrors: FieldErrors | undefined;

  constructor(code: ErrorCode, message: string, fieldErrors?: FieldErrors) {
    super(message);
    this.name = 'AppError';
    this.code = code;
    this.fieldErrors = fieldErrors;
  }

  get status(): number {
    return STATUS_BY_CODE[this.code];
  }
}

export const errors = {
  validation: (fieldErrors: FieldErrors) =>
    new AppError('VALIDATION_FAILED', 'La requête contient des valeurs invalides.', fieldErrors),
  unauthenticated: () =>
    new AppError('UNAUTHENTICATED', 'Session absente ou expirée. Veuillez vous reconnecter.'),
  notFound: () => new AppError('NOT_FOUND', 'Élément introuvable ou inaccessible.'),
  forbidden: (message: string) => new AppError('FORBIDDEN', message),
  conflict: (message: string) => new AppError('CONFLICT', message),
  businessRule: (message: string, fieldErrors?: FieldErrors) =>
    new AppError('BUSINESS_RULE_VIOLATION', message, fieldErrors),
  notImplemented: (message: string) => new AppError('NOT_IMPLEMENTED', message),
  internal: () => new AppError('INTERNAL_ERROR', 'Une erreur interne est survenue. Réessayez plus tard.'),
};
