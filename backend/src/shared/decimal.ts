/**
 * Décimaux exacts représentés en entiers mis à l'échelle (bigint), pour les
 * surfaces et quantités : aucune addition de flottants.
 */
export const DECIMAL_SCALE = 4;
const FACTOR = 10n ** BigInt(DECIMAL_SCALE);
const PATTERN = /^(-)?(\d+)(?:\.(\d+))?$/;

export function parseDecimal(value: string): bigint {
  const match = PATTERN.exec(value);
  if (!match) throw new RangeError(`Décimal invalide : ${value}`);
  const [, sign, int = '0', frac = ''] = match;
  if (frac.length > DECIMAL_SCALE) throw new RangeError(`Plus de ${DECIMAL_SCALE} décimales : ${value}`);
  const scaled = BigInt(int) * FACTOR + BigInt(frac.padEnd(DECIMAL_SCALE, '0') || '0');
  return sign ? -scaled : scaled;
}

/** Forme canonique sans zéros superflus (`12.5`, `3`, `0.0625`). */
export function formatDecimal(scaled: bigint): string {
  const negative = scaled < 0n;
  const abs = negative ? -scaled : scaled;
  const int = abs / FACTOR;
  const frac = (abs % FACTOR).toString().padStart(DECIMAL_SCALE, '0').replace(/0+$/, '');
  return `${negative ? '-' : ''}${int}${frac ? `.${frac}` : ''}`;
}

export function sumDecimals(values: readonly string[]): bigint {
  return values.reduce((total, value) => total + parseDecimal(value), 0n);
}
