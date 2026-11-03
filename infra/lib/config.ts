export type Stage = 'dev' | 'staging' | 'prod';

export interface StageConfig {
  readonly stage: Stage;
  /** Origines web autorisées (CORS) et URL de retour OAuth. */
  readonly webOrigins: readonly string[];
  readonly oauthCallbackUrls: readonly string[];
  readonly oauthLogoutUrls: readonly string[];
  /** Ressources de données conservées et protégées contre la suppression. */
  readonly protectData: boolean;
  readonly apiThrottle: { readonly rateLimit: number; readonly burstLimit: number };
  readonly cognitoDomainPrefix: string | undefined;
  readonly budget: { readonly monthlyUsd: number; readonly email: string } | undefined;
}

export const DEV_WEB_ORIGIN = 'http://localhost:8085';
export const MOBILE_CALLBACK_URL = 'fianakams://auth/callback';
export const MOBILE_LOGOUT_URL = 'fianakams://auth/logout';

type ContextReader = (key: string) => unknown;

function optionalString(read: ContextReader, key: string): string | undefined {
  const value = read(key);
  if (value === undefined || value === null || value === '') return undefined;
  if (typeof value !== 'string') throw new Error(`Le contexte CDK « ${key} » doit être une chaîne.`);
  return value;
}

export function resolveStageConfig(read: ContextReader): StageConfig {
  const stage = read('stage');
  if (stage !== 'dev' && stage !== 'staging' && stage !== 'prod') {
    throw new Error('Contexte CDK « stage » requis : dev, staging ou prod (ex. --context stage=dev).');
  }

  const webOrigin = optionalString(read, 'webOrigin');
  if (stage !== 'dev') {
    if (!webOrigin || !webOrigin.startsWith('https://')) {
      throw new Error(`Le contexte « webOrigin » (https://…) est obligatoire pour ${stage}.`);
    }
  }
  const origins = stage === 'dev' ? [webOrigin ?? DEV_WEB_ORIGIN] : [webOrigin as string];

  const budgetUsd = optionalString(read, 'budgetMonthlyUsd');
  const budgetEmail = optionalString(read, 'budgetEmail');
  if ((budgetUsd === undefined) !== (budgetEmail === undefined)) {
    throw new Error('Les contextes « budgetMonthlyUsd » et « budgetEmail » vont ensemble.');
  }
  const monthlyUsd = budgetUsd === undefined ? undefined : Number(budgetUsd);
  if (monthlyUsd !== undefined && !(monthlyUsd > 0)) {
    throw new Error('« budgetMonthlyUsd » doit être un nombre positif.');
  }

  return {
    stage,
    webOrigins: origins,
    oauthCallbackUrls: [...origins.map((o) => `${o}/auth/callback`), MOBILE_CALLBACK_URL],
    oauthLogoutUrls: [...origins.map((o) => `${o}/`), MOBILE_LOGOUT_URL],
    protectData: stage !== 'dev',
    apiThrottle: stage === 'prod' ? { rateLimit: 50, burstLimit: 100 } : { rateLimit: 10, burstLimit: 20 },
    cognitoDomainPrefix: optionalString(read, 'cognitoDomainPrefix'),
    budget:
      monthlyUsd !== undefined && budgetEmail !== undefined ? { monthlyUsd, email: budgetEmail } : undefined,
  };
}
