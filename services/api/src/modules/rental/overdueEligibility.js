import { RentalModel } from './rental.model.js';
import { overdueCandidateFilter } from './overduePolicy.js';
import { AppError } from '../../core/errors.js';
import { BookingModel } from '../booking/booking.model.js';

export async function assertNoOverdueReturn(renterId, now = new Date()) {
  // Saved Malaysian return time plus grace, with end-of-day fallback when no
  // valid time exists. Filter before limiting, including legacy stored values.
  const rows = await RentalModel.aggregate([
    { $match: { renterId, ...overdueCandidateFilter(now) } },
    { $lookup: { from: BookingModel.collection.name, localField: 'bookingId', foreignField: 'publicId', as: 'closedBooking',
      pipeline: [{ $match: { status: { $in: ['completed', 'cancelled', 'expired'] } } }, { $project: { _id: 1 } }] } },
    { $match: { closedBooking: { $size: 0 } } }, { $limit: 1 }, { $project: { _id: 1 } },
  ]);
  if (rows.length) {
    throw new AppError('Return your overdue item before making another booking. You can still message the Owner, submit your return or report an issue.',
      409, 'OVERDUE_RETURN_REQUIRED');
  }
}
