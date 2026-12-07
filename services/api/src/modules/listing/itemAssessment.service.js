import { createHash } from 'node:crypto';
import { AppError } from '../../core/errors.js';
import { aiClient } from '../../integrations/aiClient.js';
import { UploadAssetModel } from '../upload/upload.model.js';
import { uploadService } from '../upload/upload.service.js';
import { catalogItemType } from '../catalog/catalog.itemType.js';
import { ListingModel } from './listing.model.js';

export const LOCAL_POLICY = 'renthub-local-first-v1';
const digest = value => createHash('sha256').update(JSON.stringify(value)).digest('hex');
const fields = listing => listing.itemVerification?.extracted_fields ?? listing.itemVerification?.extractedFields ?? {};
const lowConfidenceReasons = new Set(['yolo_low_confidence', 'cnn_object_low_confidence',
  'model_disagreement', 'cross_photo_object_disagreement']);

export async function assessmentSnapshot(listing) {
  if (listing.deletedAt || listing.listingType !== 'physical' || !Array.isArray(listing.images) || listing.images.length < 3) return null;
  const ids = listing.images.map(ref => typeof ref === 'string' && /^(?:upload:\/\/|\/api\/v1\/uploads\/(?:public\/)?)UPL-[A-Z0-9]+(?:\/content)?$/i.test(ref)
    ? ref.match(/UPL-[A-Z0-9]+/i)[0] : null);
  if (ids.some(id => !id)) return null;
  const assets = await UploadAssetModel.find({ publicId: { $in: ids }, uploadedBy: listing.ownerId,
    purpose: 'listing_image', contentType: { $in: ['image/jpeg', 'image/png', 'image/webp'] }, size: { $lte: 10 * 1024 * 1024 } })
    .select('publicId sha256').lean();
  const byId = new Map(assets.map(row => [row.publicId, row.sha256]));
  if (ids.some(id => !byId.get(id))) return null;
  const productType = await catalogItemType(listing);
  const runtime = await aiClient.itemAssessmentStatus();
  const inputKey = digest([listing.ownerId, listing.category, listing.subcategory ?? '', listing.condition ?? '',
    listing.brand ?? '', listing.productModel ?? '', productType, ids.map(id => byId.get(id))]);
  // Timestamps/retries must not cause a second provider request for identical inputs/models.
  const decision = fields(listing).localDecision;
  const evidenceKey = digest([listing.itemVerification?.model_versions ?? {}, fields(listing).modelSignature ?? null,
    decision?.policyVersion ?? null, decision?.thresholds ?? null]);
  return { inputKey, productType, runtimeKey: runtime?.signature, key: digest([inputKey, evidenceKey, LOCAL_POLICY, runtime?.signature ?? fields(listing).modelSignature ?? null]) };
}

export function localRouting(listing, current) {
  const decision = fields(listing).localDecision;
  if (!current || listing.itemVerification?.assessmentContext?.inputKey !== current.inputKey ||
      current.runtimeKey && fields(listing).modelSignature && current.runtimeKey !== fields(listing).modelSignature) {
    return { fallbackRequired: true, geminiEligible: false, fallbackReasons: ['local_assessment_outdated'], policyVersion: LOCAL_POLICY, localCurrent: false };
  }
  if (decision?.policyVersion !== LOCAL_POLICY || typeof decision?.fallbackRequired !== 'boolean' ||
      !Array.isArray(decision.fallbackReasons) || decision.fallbackRequired && decision.fallbackReasons.length === 0) {
    return { fallbackRequired: true, geminiEligible: false, fallbackReasons: ['local_assessment_incomplete'], policyVersion: LOCAL_POLICY, localCurrent: false };
  }
  return { ...decision, localCurrent: true,
    geminiEligible: decision.fallbackRequired && decision.fallbackReasons.some(reason => lowConfidenceReasons.has(reason)) };
}

const inFlight = new Map();
export async function assessLocally(listing, { force = false, persist = true } = {}) {
  if (listing.listingType !== 'physical' || listing.deletedAt || listing.images?.length < 3) {
    throw new AppError('Use at least three stored listing photos', 422, 'ITEM_IMAGES_REQUIRED');
  }
  // Legacy local uploads may still be readable by the owned-storage adapter.
  // They never qualify for cloud forwarding, which requires immutable upload hashes.
  const current = await assessmentSnapshot(listing) ?? { productType: await catalogItemType(listing),
    inputKey: digest([listing.ownerId, listing.category, listing.subcategory, listing.condition, listing.images]) };
  if (!force && localRouting(listing, current).localCurrent) return listing;
  const key = `${listing.publicId}:${current.inputKey}`;
  // Coalesce local inference as well as provider jobs on this API process.
  let operation = inFlight.get(key);
  if (!operation) {
    operation = (async () => {
      const images = await uploadService.readOwnedReferences({ authId: listing.ownerId }, listing.images, ['listing_image']);
      return aiClient.verifyItem({ images, category: listing.category, subcategory: listing.subcategory,
        condition: listing.condition, listingType: listing.listingType, productType: current.productType });
    })();
    inFlight.set(key, operation);
    operation.finally(() => inFlight.delete(key)).catch(() => {});
  }
  let result;
  try { result = await operation; }
  catch { result = { outcome: 'unavailable', accepted: false, reasons: ['Local inference unavailable; administrator review remains available'] }; }
  const checkedAt = new Date();
  const verification = { ...result, assessmentContext: { inputKey: current.inputKey, policyVersion: LOCAL_POLICY, checkedAt } };
  const historical = structuredClone(verification);
  for (const image of historical.extracted_fields?.images ?? []) {
    delete image.annotatedImageJpeg;
    if (image.attributeCnn) {
      delete image.attributeCnn.inputCropJpeg;
      for (const cam of image.attributeCnn.gradCam ?? []) delete cam.imageJpeg;
    }
  }
  const history = { checkedAt, images: [...listing.images], category: listing.category,
    subcategory: listing.subcategory, condition: listing.condition, result: historical };
  if (persist) {
    const saved = await ListingModel.findOneAndUpdate({ _id: listing._id, updatedAt: listing.updatedAt, deletedAt: null },
      { $set: { itemVerification: verification }, $push: { itemVerificationHistory: { $each: [history], $slice: -10 } } }, { new: true });
    if (!saved) {
      const fresh = await ListingModel.findById(listing._id);
      const snapshot = fresh && await assessmentSnapshot(fresh);
      if (snapshot?.inputKey === current.inputKey && localRouting(fresh, snapshot).localCurrent) {
        listing.itemVerification = fresh.itemVerification;
        listing.updatedAt = fresh.updatedAt;
        return fresh;
      }
      throw new AppError('Listing changed during assessment. Refresh and retry.', 409, 'ITEM_ASSESSMENT_STALE');
    }
    listing.itemVerification = saved.itemVerification;
    listing.updatedAt = saved.updatedAt;
    return saved;
  }
  listing.itemVerification = verification;
  listing.itemVerificationHistory = [...listing.itemVerificationHistory, history].slice(-10);
  return listing;
}
