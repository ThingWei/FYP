import mongoose from 'mongoose';
import { paymentDeadlineExpression } from './bookingDeadlines.js';
import { bookingListFilter, bookingListSort } from './bookingFilters.js';
import { AvailabilityModel } from '../listing/availability.model.js';
import { blockingBookingCriteria } from '../listing/availabilityRules.js';
import { BookingModel } from './booking.model.js';

function identifiers(id) {
  const values = [{ publicId: id }];
  if (mongoose.isValidObjectId(id)) values.push({ _id: id });
  return values;
}

export const bookingRepository = {
  create: (data) => BookingModel.create(data),
  findByIdempotencyKey: (renterId, idempotencyKey) =>
    BookingModel.findOne({ renterId, idempotencyKey }).select(
      '+idempotencyKey +idempotencyFingerprint',
    ),
  findById: (id) => BookingModel.findOne({ $or: identifiers(id) }),
  findOwnPendingOverlap: ({ renterId, listingId, listingType = 'physical', startDate, endDate }) =>
    BookingModel.findOne({
      renterId,
      listingId,
      listingType,
      status: 'pending',
      $and: [
        { $or: [{ expiresAt: { $gt: new Date() } }, { expiresAt: null }] },
        { $or: [{ paymentStatus: { $ne: 'unpaid' } }, { $expr: { $gt: [paymentDeadlineExpression, new Date()] } }] },
      ],
      // Service appointments can be back-to-back; physical dates are inclusive.
      startDate: { [listingType === 'service' ? '$lt' : '$lte']: endDate },
      endDate: { [listingType === 'service' ? '$gt' : '$gte']: startDate },
    // Prefer the paid request when legacy duplicates coexist (authorized sorts
    // before unpaid), so recovery does not invite another payment.
    }).sort({ paymentStatus: 1, createdAt: -1 }).select('publicId').lean(),
  findParticipantBooking: (id, identity) =>
    BookingModel.findOne({
      $or: identifiers(id),
      $and: [
        {
          $or: [
            { renterId: identity.authId },
            { ownerId: identity.authId },
            ...(identity.roles.includes('admin') ? [{}] : []),
          ],
        },
      ],
    }),

  async listFor({ field, identityId, page, limit, status, filters = {} }) {
    const filter = { ...bookingListFilter({ ...filters, ...(status && { status }) }), [field]: identityId, archivedBy: filters.archived === 'true' || filters.archived === true ? identityId : { $ne: identityId } };
    const [items, total] = await Promise.all([
      BookingModel.find(filter)
        .sort(bookingListSort(filters.sort))
        .skip((page - 1) * limit)
        .limit(limit),
      BookingModel.countDocuments(filter),
    ]);
    return [items, total];
  },

  async listAdmin({ page, limit, status, filters = {} }) {
    const filter = bookingListFilter({ ...filters, ...(status && { status }) });
    const [items, total] = await Promise.all([
      BookingModel.find(filter)
        .sort(filters.sort ? bookingListSort(filters.sort) : { updatedAt: -1, _id: -1 })
        .skip((page - 1) * limit)
        .limit(limit),
      BookingModel.countDocuments(filter),
    ]);
    return [items, total];
  },

  findConflict: ({ listingId, startDate, endDate, excludeId }) =>
    BookingModel.findOne({
      listingId,
      ...blockingBookingCriteria(),
      startDate: { $lte: endDate },
      endDate: { $gte: startDate },
      ...(excludeId && { publicId: { $ne: excludeId } }),
    }).lean(),

  findCompetingPending: ({ listingId, startDate, endDate, excludeId }) =>
    BookingModel.find({
      listingId,
      listingType: 'physical',
      status: 'pending',
      startDate: { $lte: endDate },
      endDate: { $gte: startDate },
      publicId: { $ne: excludeId },
    }),

  claimPendingAsExpired: (id, expiredAt, reason) =>
    BookingModel.findOneAndUpdate(
      { publicId: id, status: 'pending' },
      {
        $set: {
          status: 'expired',
          expiredAt,
          cancellationReason: reason,
        },
      },
      { new: true },
    ),

  findBlackout: (listingId, startDate, exclusiveEnd) =>
    AvailabilityModel.findOne({
      listingId,
      unavailableRanges: {
        $elemMatch: {
          start: { $lt: exclusiveEnd },
          end: { $gt: startDate },
        },
      },
    }).lean(),
};
