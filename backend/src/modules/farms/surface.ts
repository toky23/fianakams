import { formatDecimal, parseDecimal, sumDecimals } from '../../shared/decimal.js';
import { errors } from '../../shared/errors.js';
import type { Land } from './model.js';

export interface LandSurfaceSummary {
  readonly plotsSurfaceHa: string;
  readonly remainingSurfaceHa: string;
}

export function summarizeLandSurface(land: Land, plotSurfacesHa: readonly string[]): LandSurfaceSummary {
  const used = sumDecimals(plotSurfacesHa);
  return {
    plotsSurfaceHa: formatDecimal(used),
    remainingSurfaceHa: formatDecimal(parseDecimal(land.surfaceHa) - used),
  };
}

/**
 * Refuse une parcelle dont l'ajout dépasserait la surface du terrain. En AWS, ce
 * contrôle devra s'exécuter dans la même transaction que l'écriture.
 */
export function assertPlotFitsLand(
  land: Land,
  existingPlotSurfacesHa: readonly string[],
  newPlotSurfaceHa: string,
): void {
  const total = sumDecimals([...existingPlotSurfacesHa, newPlotSurfaceHa]);
  if (total > parseDecimal(land.surfaceHa)) {
    throw errors.businessRule('La somme des parcelles dépasserait la surface du terrain.', {
      surfaceHa: [
        `Disponible : ${summarizeLandSurface(land, existingPlotSurfacesHa).remainingSurfaceHa} ha sur ${land.surfaceHa} ha.`,
      ],
    });
  }
}
