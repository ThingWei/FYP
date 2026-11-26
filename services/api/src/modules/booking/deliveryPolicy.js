import { AppError } from '../../core/errors.js';

export const DELIVERY_SCOPE = 'dropoff_only';

export function validateDeliveryPricing(value, { complete = true } = {}) {
  if (value == null) return true; // Absence retains the legacy fixed-fee model.
  if (typeof value !== 'object' || Array.isArray(value) ||
      Object.keys(value).some(key => !['mode', 'baseFee', 'perKm', 'maxDistanceKm', 'scope'].includes(key)) ||
      value.mode !== 'distance' || value.scope !== DELIVERY_SCOPE) {
    throw new Error('Choose valid delivery pricing and delivery to renter only.');
  }
  for (const key of ['baseFee', 'perKm']) {
    if (!complete && value[key] === undefined) continue;
    if (typeof value[key] !== 'number' || !Number.isFinite(value[key]) || value[key] < 0 || value[key] > 100000 ||
        Math.abs(value[key] * 100 - Math.round(value[key] * 100)) > 0.00001) {
      throw new Error('Delivery prices must be nonnegative amounts with at most two decimals.');
    }
  }
  if ((complete || value.maxDistanceKm !== undefined) &&
      (typeof value.maxDistanceKm !== 'number' || !Number.isFinite(value.maxDistanceKm) || value.maxDistanceKm < 0.1 || value.maxDistanceKm > 1000)) {
    throw new Error('Choose a delivery range from 0.1 to 1000 km.');
  }
  return true;
}

export function deliveryAmount(config, meters) {
  validateDeliveryPricing(config);
  if (!Number.isFinite(meters) || meters < 0 || meters > 2000000) {
    throw new AppError('A road route could not be confirmed.', 422, 'DELIVERY_ROUTE_UNAVAILABLE');
  }
  if (meters > config.maxDistanceKm * 1000 + 0.001) {
    throw new AppError('This address is outside the Owner’s delivery range. Choose another address or pickup.', 409, 'DELIVERY_OUT_OF_RANGE');
  }
  const baseCents = Math.round(config.baseFee * 100);
  const distanceCents = Math.round(meters * Math.round(config.perKm * 100) / 1000);
  return {
    mode: 'distance', scope: DELIVERY_SCOPE,
    baseFee: baseCents / 100, perKm: config.perKm,
    maxDistanceKm: config.maxDistanceKm,
    distanceMeters: meters, distanceKm: Math.round(meters / 100) / 10,
    distanceCharge: distanceCents / 100,
    total: (baseCents + distanceCents) / 100, currency: 'MYR',
  };
}
