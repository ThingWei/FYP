import { randomUUID } from 'node:crypto';
import path from 'node:path';
import { AppError } from '../../core/errors.js';
import { env } from '../../config/env.js';
import { storageAdapter } from '../../integrations/storageAdapter.js';
import { ClaimModel } from '../dispute/claim.model.js';
import { DisputeModel } from '../dispute/dispute.model.js';
import { DisputeMessageModel } from '../dispute/disputeMessage.model.js';
import { RentalModel } from '../rental/rental.model.js';
import { ListingModel } from '../listing/listing.model.js';
import { UserModel } from '../user/user.model.js';
import { MessageModel } from '../communication/message.model.js';
import { UploadAssetModel, UPLOAD_PURPOSES } from './upload.model.js';

const PUBLIC_PURPOSES = new Set(['listing_image', 'avatar']);
const OWNER_ADMIN_PURPOSES = new Set(['vehicle_grant', 'verification_holder_photo']);
const TYPES = [
  { type: 'image/jpeg', extension: '.jpg', matches: (b) => b[0] === 0xff && b[1] === 0xd8 && b[2] === 0xff },
  { type: 'image/png', extension: '.png', matches: (b) => b.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10])) },
  { type: 'image/webp', extension: '.webp', matches: (b) => b.subarray(0, 4).toString() === 'RIFF' && b.subarray(8, 12).toString() === 'WEBP' },
  { type: 'application/pdf', extension: '.pdf', matches: (b) => b.subarray(0, 5).toString() === '%PDF-' },
];

function detectedType(buffer) {
  return TYPES.find((candidate) => candidate.matches(buffer));
}

async function participantMayRead(identity, reference) {
  const caseIds = await DisputeMessageModel.distinct('disputeId', { evidence: reference });
  if (caseIds.length && await DisputeModel.exists({ publicId: { $in: caseIds },
    $or: [{ raisedById: identity.authId }, { respondentId: identity.authId }] })) return true;
  if (await MessageModel.exists({
    'attachment.reference': reference,
    recalledAt: null,
    deletedFor: { $ne: identity.authId },
    $or: [{ senderId: identity.authId }, { recipientId: identity.authId }],
  })) return true;
  if (await RentalModel.exists({
    $and: [
      { $or: [{ renterId: identity.authId }, { ownerId: identity.authId }] },
      {
        $or: [
          { 'handover.evidence': reference },
          { 'returnSubmission.evidence': reference },
        ],
      },
    ],
  })) return true;
  if (await DisputeModel.exists({
    $and: [
      {
        $or: [
          { raisedById: identity.authId },
          { respondentId: identity.authId },
        ],
      },
      { $or: [{ evidence: reference }, { 'responses.evidence': reference }] },
    ],
  })) return true;
  return Boolean(await ClaimModel.exists({
    $or: [{ ownerId: identity.authId }, { renterId: identity.authId }],
    evidence: reference,
  }));
}

export const uploadService = {
  async assertOwnedImageReferences(identity, references, purposes) {
    if (!Array.isArray(references) || references.length < 1 || references.length > 10 ||
        new Set(references).size !== references.length) {
      throw new AppError('Add one to ten distinct condition photos', 400, 'CONDITION_PHOTOS_REQUIRED');
    }
    await this.assertOwnedReferences(identity, references, purposes);
    const ids = references.filter((reference) => reference.startsWith('upload://'))
      .map((reference) => reference.match(/UPL-[A-Z0-9]+/i)?.[0]);
    if (references.some((reference) => /\.pdf$/i.test(reference))) {
      throw new AppError('Condition evidence must be photos', 400, 'CONDITION_PHOTOS_REQUIRED');
    }
    if (ids.length && await UploadAssetModel.countDocuments({
      publicId: { $in: ids }, uploadedBy: identity.authId, purpose: { $in: purposes },
      contentType: { $in: ['image/jpeg', 'image/png', 'image/webp'] },
    }) !== ids.length) {
      throw new AppError('Condition evidence must be photos', 400, 'CONDITION_PHOTOS_REQUIRED');
    }
  },

  async readOwnedReferences(identity, references, purposes) {
    const stored = (references ?? []).filter(
      (item) => item.startsWith('upload://') || item.startsWith('/api/v1/uploads/'),
    );
    if (!stored.length) return [];
    await this.assertOwnedReferences(identity, stored, purposes);
    const ids = stored.map((reference) => reference.match(/UPL-[A-Z0-9]+/i)[0]);
    const assets = await UploadAssetModel.find({ publicId: { $in: ids } });
    const byId = new Map(assets.map((asset) => [asset.publicId, asset]));
    return Promise.all(ids.map(async (id) => {
      const asset = byId.get(id);
      const buffer = await storageAdapter.download(asset.storagePath, asset.storageProvider ?? null);
      return {
        content_base64: buffer.toString('base64'),
        content_type: asset.contentType,
        filename: asset.originalName,
      };
    }));
  },

  async assertOwnedReferences(identity, references, purposes) {
    const stored = (references ?? []).filter(
      (item) => item.startsWith('upload://') || item.startsWith('/api/v1/uploads/'),
    );
    if (!stored.length) return;
    const ids = stored.map((reference) => {
      const match = reference.match(/UPL-[A-Z0-9]+/i);
      return match?.[0];
    });
    if (ids.some((id) => !id)) {
      throw new AppError('Invalid upload reference', 400, 'INVALID_UPLOAD_REFERENCE');
    }
    const count = await UploadAssetModel.countDocuments({
      publicId: { $in: ids },
      uploadedBy: identity.authId,
      purpose: { $in: purposes },
    });
    if (count !== new Set(ids).size) {
      throw new AppError(
        'An upload is missing, belongs to another account, or has the wrong purpose',
        400,
        'INVALID_UPLOAD_REFERENCE',
      );
    }
  },

  async create(identity, purpose, file) {
    if (!UPLOAD_PURPOSES.includes(purpose)) {
      throw new AppError('Invalid upload purpose', 400, 'INVALID_UPLOAD_PURPOSE');
    }
    if (!file?.buffer?.length) {
      throw new AppError('A file is required', 400, 'FILE_REQUIRED');
    }
    const maxBytes = ['verification_document', 'verification_holder_photo', 'vehicle_grant'].includes(purpose) ? env.maxVerificationUploadBytes : env.maxUploadBytes;
    if (file.buffer.length > maxBytes) {
      throw new AppError('File exceeds the upload size limit', 413, 'FILE_TOO_LARGE', { maxBytes });
    }
    const detected = detectedType(file.buffer);
    if (!detected) {
      throw new AppError('Only JPEG, PNG, WebP, and PDF files are accepted', 415, 'UNSUPPORTED_FILE');
    }
    if (
      ['vehicle_grant', 'verification_holder_photo'].includes(purpose) || purpose === 'listing_image' ||
      purpose === 'avatar' ||
      purpose === 'message_image'
    ) {
      if (!detected.type.startsWith('image/')) {
        throw new AppError('This upload purpose requires an image', 415, 'IMAGE_REQUIRED');
      }
    }
    if (purpose === 'verification_document' && detected.type === 'application/pdf') {
      throw new AppError('Identity documents must be JPEG, PNG, or WebP images', 415, 'IMAGE_REQUIRED');
    }
    const publicId = `UPL-${randomUUID().replaceAll('-', '').toUpperCase()}`;
    const visibility = PUBLIC_PURPOSES.has(purpose) ? 'public' : 'private';
    const storagePath = `${visibility}/${identity.authId.replace(/[^a-z0-9_-]/gi, '_')}/${publicId}${detected.extension}`;
    const stored = await storageAdapter.upload({
      storagePath,
      buffer: file.buffer,
      contentType: detected.type,
      isPublic: visibility === 'public',
    });
    try {
      return await UploadAssetModel.create({
        publicId,
        uploadedBy: identity.authId,
        purpose,
        visibility,
        originalName: path
          .basename(file.originalname || `upload${detected.extension}`)
          .replace(/[\u0000-\u001f\u007f]/g, '_'),
        contentType: detected.type,
        size: file.size,
        storageProvider: stored.provider,
        storagePath,
        sha256: storageAdapter.checksum(file.buffer),
      });
    } catch (error) {
      await storageAdapter.delete(storagePath, stored.provider);
      throw error;
    }
  },

  async getPublic(id) {
    const asset = await UploadAssetModel.findOne({ publicId: id, visibility: 'public' });
    if (!asset) throw new AppError('Upload not found', 404, 'NOT_FOUND');
    return asset;
  },

  async getOwnedReference(identity, reference, purpose) {
    await this.assertOwnedReferences(identity, [reference], [purpose]);
    const id = reference.match(/UPL-[A-Z0-9]+/i)?.[0];
    const asset = await UploadAssetModel.findOne({
      publicId: id,
      uploadedBy: identity.authId,
      purpose,
    });
    if (!asset) {
      throw new AppError('Upload not found', 404, 'NOT_FOUND');
    }
    return asset;
  },

  async getPrivate(identity, id) {
    const asset = await UploadAssetModel.findOne({ publicId: id });
    if (!asset) throw new AppError('Upload not found', 404, 'NOT_FOUND');
    if (asset.visibility === 'public') return asset;
    const isAdmin = identity.roles?.includes('admin');
    const reference = `upload://${asset.publicId}`;
    if (asset.uploadedBy !== identity.authId && !isAdmin &&
        (OWNER_ADMIN_PURPOSES.has(asset.purpose) || !(await participantMayRead(identity, reference)))) {
      throw new AppError('You cannot access this upload', 403, 'FORBIDDEN');
    }
    return asset;
  },

  async remove(identity, id) {
    const asset = await UploadAssetModel.findOne({ publicId: id });
    if (!asset) throw new AppError('Upload not found', 404, 'NOT_FOUND');
    if (asset.uploadedBy !== identity.authId && !identity.roles?.includes('admin')) {
      throw new AppError('You cannot delete this upload', 403, 'FORBIDDEN');
    }
    const reference = `upload://${asset.publicId}`;
    const publicPath = `/api/v1/uploads/public/${asset.publicId}/content`;
    const used = await Promise.all([
      UserModel.exists({
        $or: [
          { avatarUrl: publicPath },
          { 'verification.documentRefs': reference },
          { 'verification.holderPhotoRef': reference },
          { 'verification.history.documentRefs': reference },
          { 'verification.history.holderPhotoRef': reference },
        ],
      }),
      ListingModel.exists({ $or: [
        { vehicleGrantRef: reference },
        { 'vehicleGrantReview.reference': reference },
        { images: publicPath },
        { images: reference },
        { 'itemVerificationHistory.images': publicPath },
        { 'itemVerificationHistory.images': reference },
      ] }),
      RentalModel.exists({
        $or: [
          { 'handover.evidence': reference },
          { 'returnSubmission.evidence': reference },
        ],
      }),
      DisputeModel.exists({
        $or: [{ evidence: reference }, { 'responses.evidence': reference }],
      }),
      DisputeMessageModel.exists({ evidence: reference }),
      ClaimModel.exists({ evidence: reference }),
      MessageModel.exists({ $or: [
        { 'attachment.reference': reference },
        { 'originalContent.attachment.reference': reference },
        { 'editHistory.attachment.reference': reference },
      ] }),
    ]);
    if (used.some(Boolean)) {
      throw new AppError('This upload is already attached to a record', 409, 'UPLOAD_IN_USE');
    }
    await storageAdapter.delete(asset.storagePath, asset.storageProvider ?? null);
    await asset.deleteOne();
    return { id: asset.publicId, deleted: true };
  },

  read(asset) {
    if (!asset.storageProvider) throw new AppError('This file has no recorded storage provider', 503, 'STORAGE_UNAVAILABLE');
    return storageAdapter.download(asset.storagePath, asset.storageProvider);
  },
};
