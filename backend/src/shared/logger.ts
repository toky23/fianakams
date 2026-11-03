export type LogLevel = 'debug' | 'info' | 'warn' | 'error';

/** Champs techniques uniquement : jamais de JWT, de corps de requête ni de données métier complètes. */
export type LogFields = Record<string, string | number | boolean | null | undefined>;

export interface Logger {
  log(level: LogLevel, event: string, fields?: LogFields): void;
}

export const consoleJsonLogger: Logger = {
  log(level, event, fields = {}) {
    const line = JSON.stringify({ level, event, time: new Date().toISOString(), ...fields });
    if (level === 'error' || level === 'warn') console.error(line);
    else console.log(line);
  },
};

export const silentLogger: Logger = {
  log() {},
};
