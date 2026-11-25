import { env } from '../../config/env.js';
import { physicalRentalDate, physicalRentalReturnDeadline } from '../../core/calendarDate.js';

export function overdueCandidateFilter(now = new Date(), graceHours = env.overdueGraceHours) {
  const dateText = { $dateToString: { date: '$endDate', format: '%Y-%m-%d', timezone: 'UTC', onNull: null } };
  const midnight = { $dateFromString: { dateString: dateText, timezone: 'UTC', onError: null, onNull: null } };
  const fallback = { $add: [midnight, 16 * 3600000] };
  const time = { $convert: { input: '$returnTime', to: 'string', onError: '', onNull: '' } };
  const validTime = { $regexMatch: { input: time, regex: '^([01]\\d|2[0-3]):[0-5]\\d$' } };
  const appointment = { $dateFromString: { dateString: { $concat: [dateText, 'T', time, ':00'] },
    timezone: 'Asia/Kuala_Lumpur', onError: null, onNull: null } };
  const deadline = { $add: [{ $cond: [validTime, appointment, fallback] }, graceHours * 3600000] };
  return { listingType: 'physical', status: { $in: ['active', 'overdue', 'disputed'] },
    $nor: [{ 'handover.version': 2, 'handover.receiptStatus': { $ne: 'acknowledged' } }],
    endDate: { $lt: new Date(physicalRentalDate(now).getTime() + 86400000) },
    $expr: { $and: [{ $ne: [deadline, null] }, { $lte: [deadline, now] }] },
    'returnSubmission.recordedAt': null };
}

export function overdueSince(rental, graceHours = env.overdueGraceHours) {
  if (rental.listingType !== 'physical' || !rental.endDate || rental.returnSubmission?.recordedAt ||
      rental.handover?.version === 2 && rental.handover.receiptStatus !== 'acknowledged' ||
      !['active', 'overdue', 'disputed'].includes(rental.status)) return null;
  try { return new Date(physicalRentalReturnDeadline(rental.endDate, rental.returnTime).getTime() + graceHours * 3600000); }
  catch { return null; }
}

export function overdueSummary(rental, now = new Date(), graceHours = env.overdueGraceHours) {
  const since = overdueSince(rental, graceHours);
  const overdue = Boolean(since && since <= now);
  return { isOverdue: overdue, needsAttention: overdue && now - since >= 86400000,
    ...(overdue && { since: since.toISOString() }) };
}
