import mongoose from 'mongoose';
import { createHash, randomBytes } from 'node:crypto';
import { AppError } from '../../core/errors.js';
import { env } from '../../config/env.js';
import { BookingModel } from './booking.model.js';
import { RentalModel } from '../rental/rental.model.js';
import { agreementTerms } from './agreementTerms.js';
import { serviceProofAdapter } from '../../integrations/serviceProofAdapter.js';
import { withOperationLock } from './bookingRequestLock.js';

const schema = new mongoose.Schema({
  _id: String, listingId: { type: String, required: true, index: true },
  proofKey: { type: String, required: true, unique: true }, digest: { type: String, required: true },
  snapshot: { type: mongoose.Schema.Types.Mixed, required: true, select: false },
  status: { type: String, enum: ['queued', 'recording', 'recorded', 'retry'], default: 'queued', index: true },
  attempts: { type: Number, default: 0 }, nextAttemptAt: { type: Date, default: Date.now, index: true },
  proof: { type: mongoose.Schema.Types.Mixed },
}, { timestamps: true, strict: 'throw' });
export const ServiceAgreementProofModel = mongoose.models.ServiceAgreementProof ?? mongoose.model('ServiceAgreementProof', schema);
const iso = value => value ? new Date(value).toISOString() : null;
function snapshot(booking, salt) {
  return { version: 1, salt, bookingId: booking.publicId, listingId: booking.listingId,
    renterId: booking.renterId, ownerId: booking.ownerId, title: booking.listingTitle,
    start: iso(booking.startDate), end: iso(booking.endDate),
    venue: booking.serviceVenue ?? null, venueMode: booking.serviceVenueMode ?? null,
    termsVersion: booking.agreement?.version, termsHash: booking.agreement?.termsHash,
    renterAcceptedAt: iso(booking.agreement?.acceptedAt), ownerApprovedAt: iso(booking.decidedAt),
    charges: Object.fromEntries(['baseAmount', 'platformFee', 'total', 'currency', 'rewardDiscount']
      .map(key => [key, booking.pricing?.[key] ?? (key === 'currency' ? 'MYR' : 0)])) };
}
export const serviceAgreementDigest = value => `0x${createHash('sha256').update(JSON.stringify(value)).digest('hex')}`;
export async function serviceProofEligible(booking) {
  const terms = agreementTerms(booking?.agreement?.version);
  return Boolean(booking?.listingType === 'service' &&
    !['pending', 'rejected'].includes(booking.status) &&
    ['service', 'legacy'].includes(terms?.listingType) &&
    booking.agreement?.acceptedAt && booking.decidedAt && terms?.termsHash === booking.agreement?.termsHash &&
    await RentalModel.exists({ bookingId: booking.publicId, listingType: 'service' }));
}
// Called under the booking/listing lock, including approval-journal recovery.
export async function queueServiceAgreementProof(bookingId) {
  const booking = await BookingModel.findOne({ publicId: bookingId });
  if (!await serviceProofEligible(booking)) throw new AppError('This service agreement does not have the saved acceptance and approval needed for proof.', 409, 'SERVICE_PROOF_NOT_ELIGIBLE');
  let record = await ServiceAgreementProofModel.findById(bookingId);
  if (!record) {
    const saved = snapshot(booking, randomBytes(32).toString('hex'));
    record = await ServiceAgreementProofModel.create({ _id: bookingId, listingId: booking.listingId,
      proofKey: `0x${randomBytes(32).toString('hex')}`, digest: serviceAgreementDigest(saved), snapshot: saved });
  }
  else if (record.status === 'retry') { record.status = 'queued'; record.nextAttemptAt = new Date(); await record.save(); }
  return record;
}

export async function serviceAgreementProofView(booking) {
  const row = await ServiceAgreementProofModel.findById(booking.publicId).select('+snapshot').lean();
  const eligible = await serviceProofEligible(booking);
  if (!row) return { kind: 'service_agreement_hash', proofState: 'not_recorded', canRecordProof: eligible, proof: null };
  if (serviceAgreementDigest(snapshot(booking, row.snapshot.salt)) !== row.digest) {
    return { kind: 'service_agreement_hash', proofState: 'changed', canRecordProof: false, proof: null };
  }
  if (row.status === 'recorded') {
    const proof = await serviceProofAdapter.verify(row);
    return { kind: 'service_agreement_hash', proofState: proof ? 'recorded' : 'unavailable', canRecordProof: false,
      proof: proof ? { ...proof, digest: row.digest, proofKey: row.proofKey, status: 'confirmed', signatureTransactionHashes: [] } : null };
  }
  return { kind: 'service_agreement_hash', proofState: env.blockchainMode !== 'ganache' ? 'unavailable'
    : row.status === 'retry' ? 'retry' : 'pending', canRecordProof: eligible && row.status === 'retry', proof: null };
}

let running = false;
export async function runServiceAgreementProofJobs({ limit = 20, now = new Date() } = {}) {
  if (running || env.blockchainMode !== 'ganache') return { skipped: true };
  running = true;
  let recorded = 0, pending = 0;
  try {
    const candidates = await ServiceAgreementProofModel.find({ status: { $ne: 'recorded' }, nextAttemptAt: { $lte: now } })
      .sort({ nextAttemptAt: 1, _id: 1 }).limit(Math.min(limit, 100)).select('listingId').lean();
    for (const candidate of candidates) {
      try { await withOperationLock('listing-decision', candidate.listingId, async ensureOwned => {
        const row = await ServiceAgreementProofModel.findById(candidate._id).select('+snapshot');
        if (!row || row.status === 'recorded' || row.nextAttemptAt > now) return;
        // Preserve the saved commitment even if the booking later changes state.
        if (serviceAgreementDigest(row.snapshot) !== row.digest) throw new Error('snapshot_changed');
        row.status = 'recording'; row.attempts++; row.nextAttemptAt = new Date(now.getTime() + 60000);
        await ensureOwned(); await row.save();
        try {
          const proof = await serviceProofAdapter.record({ proofKey: row.proofKey, digest: row.digest,
            onSubmitted: async value => { await ensureOwned(); row.proof = value; await row.save(); } });
          await ensureOwned(); row.proof = proof; row.status = 'recorded'; await row.save(); recorded++;
        } catch {
          row.status = 'retry'; row.nextAttemptAt = new Date(now.getTime() + Math.min(300000, 30000 * 2 ** Math.min(row.attempts, 3)));
          await ensureOwned(); await row.save(); pending++;
        }
      }); } catch { pending++; }
    }
    return { recorded, pending };
  } finally { running = false; }
}
