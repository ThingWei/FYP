import mongoose from 'mongoose';
import { overdueSummary } from './overduePolicy.js';

export const RENTAL_STATUSES = [
  'scheduled',
  'active',
  'overdue',
  'return_submitted',
  'completion_pending',
  'completed',
  'disputed',
  'cancelled',
  'expired',
];

const evidenceSchema = new mongoose.Schema(
  {
    condition: { type: String, trim: true, maxlength: 120 },
    notes: { type: String, trim: true, maxlength: 1000, default: '' },
    evidence: {
      type: [{ type: String, trim: true, maxlength: 500 }],
      validate: {
        validator: (items) => items.length <= 10,
        message: 'A maximum of 10 evidence files is allowed',
      },
      default: [],
    },
    recordedAt: Date,
  },
  { _id: false },
);

const handoverSchema = new mongoose.Schema({
  ...evidenceSchema.obj,
  version: Number,
  handoverId: String,
  receiptStatus: { type: String, enum: ['pending', 'processing', 'acknowledged'] },
  acceptedAt: Date,
  acknowledgedAt: Date,
  acknowledgedBy: String,
  reviewNeededAt: Date,
}, { _id: false });

const extensionSchema = new mongoose.Schema(
  {
    id: String,
    previousEndDate: Date,
    extraDays: { type: Number, min: 1 },
    dailyRate: { type: Number, min: 0 },
    amount: { type: Number, min: 0 },
    paymentStatus: { type: String, enum: ['unpaid', 'authorized', 'captured', 'voided'], default: 'unpaid' },
    authorizationId: String,
    expiresAt: Date,
    requestedEndDate: Date,
    reason: { type: String, trim: true, maxlength: 500, default: '' },
    status: {
      type: String,
      enum: ['none', 'pending', 'approved', 'rejected'],
      default: 'none',
    },
    ownerReason: { type: String, trim: true, maxlength: 500, default: '' },
    requestedAt: Date,
    decidedAt: Date,
  },
  { _id: false },
);

const rentalSchema = new mongoose.Schema(
  {
    lifecycleRevision: { type: Number, default: 0, select: false },
    publicId: { type: String, required: true, unique: true },
    bookingId: { type: String, required: true, unique: true, index: true },
    listingId: { type: String, required: true, index: true },
    listingType: { type: String, enum: ['physical', 'service'], required: true },
    category: { type: String, immutable: true },
    requiredLicenceClass: { type: String, immutable: true },
    renterId: { type: String, required: true, index: true },
    ownerId: { type: String, required: true, index: true },
    startDate: { type: Date, required: true },
    endDate: { type: Date, required: true },
    status: { type: String, enum: RENTAL_STATUSES, default: 'scheduled', index: true },
    expiredAt: Date,
    expiryReason: { type: String, enum: ['not_collected'] },
    nonCollectionConfirmation: { type: new mongoose.Schema({
      confirmedBy: { type: String, required: true },
      confirmedAt: { type: Date, required: true },
      handoverId: { type: String, required: true },
    }, { _id: false }), default: undefined },
    handover: { type: handoverSchema },
    returnSubmission: { type: evidenceSchema },
    returnOutcome: {
      condition: { type: String, trim: true, maxlength: 120 },
      notes: { type: String, trim: true, maxlength: 1000, default: '' },
      depositDeduction: { type: Number, min: 0, default: 0 },
      confirmedAt: Date,
    },
    serviceDeliveredAt: Date,
    serviceCompletedAt: Date,
    extension: { type: extensionSchema, default: () => ({ status: 'none' }) },
    extensionHistory: { type: [extensionSchema], default: [] },
    automation: {
      startReminderSentAt: Date,
      dueReminderSentAt: Date,
      overdueNotifiedAt: Date,
      overdueEscalatedAt: Date,
      overdueEscalationDeadline: Date,
      serviceDueReminderSentAt: Date,
      completionReminderSentAt: Date,
      lastProcessedAt: Date,
    },
    contractAddress: String,
    pickupTime: { type: String, match: /^([01]\d|2[0-3]):[0-5]\d$/ },
    returnTime: { type: String, match: /^([01]\d|2[0-3]):[0-5]\d$/ },
    appointmentTimezone: { type: String, enum: ['Asia/Kuala_Lumpur'] },
    transactionHash: String,
    blockchain: {
      mode: { type: String, enum: ['disabled', 'ganache'], default: 'disabled' },
      status: {
        type: String,
        enum: ['unavailable', 'confirmed', 'failed'],
        default: 'unavailable',
      },
      localPrototype: { type: Boolean, default: true },
      network: { type: String, trim: true, default: 'ganache-local' },
      action: { type: String, trim: true, default: 'none' },
      contractAddress: { type: String, trim: true, default: '' },
      deploymentTransactionHash: { type: String, trim: true, default: '' },
      lastTransactionHash: { type: String, trim: true, default: '' },
      signatureTransactionHashes: { type: [String], default: [] },
      contractState: { type: String, trim: true, default: '' },
      unitPolicy: { type: String, trim: true, default: '' },
      error: { type: String, trim: true, default: '' },
      updatedAt: Date,
    },
  },
  {
    timestamps: true,
    strict: 'throw',
    toJSON: {
      transform: (_document, value) => {
        value.id = value.publicId;
        delete value._id;
        delete value.__v;
        delete value.lifecycleRevision;
        value.overdueInfo = overdueSummary(value);
        value.returnAllowed = _document.$locals.returnAllowed ??
          (value.listingType === 'physical' && !value.returnSubmission?.recordedAt &&
            ['active', 'overdue'].includes(value.status));
        return value;
      },
    },
  },
);

rentalSchema.pre('validate', function validateEvidence() {
  if (this.listingType === 'service') {
    this.handover = undefined;
    this.returnSubmission = undefined;
    this.returnOutcome = undefined;
  }
});

export const RentalModel =
  mongoose.models.Rental ?? mongoose.model('Rental', rentalSchema);
