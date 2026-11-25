import 'calendar_date.dart';

/// Presentation only: never changes payment, reservation or expiry rules.
String rentalStageLabel({
  String? bookingStatus,
  String? rentalStatus,
  String? paymentStatus,
  bool expired = false,
  bool service = false,
  bool overdue = false,
  int? handoverVersion,
  String? receiptStatus,
  bool reviewNeeded = false,
  DateTime? end,
  DateTime? now,
}) {
  if (expired || bookingStatus == 'expired' || rentalStatus == 'expired') {
    return 'Expired';
  }
  if (bookingStatus == 'cancelled' || rentalStatus == 'cancelled') {
    return 'Cancelled';
  }
  if (bookingStatus == 'rejected') return 'Declined';
  if (bookingStatus == 'pending') {
    return paymentStatus == 'unpaid'
        ? 'Awaiting payment'
        : 'Awaiting Owner approval';
  }
  if (!service && overdue && ['active', 'overdue'].contains(rentalStatus)) {
    return 'Return overdue';
  }
  if (!service &&
      rentalStatus == 'scheduled' &&
      handoverVersion == 2 &&
      receiptStatus != 'acknowledged') {
    if (reviewNeeded ||
        end != null &&
            calendarDate(end).isBefore(malaysiaCalendarToday(now: now))) {
      return 'Handover needs review';
    }
    return receiptStatus == 'processing'
        ? 'Confirming item receipt'
        : 'Awaiting renter confirmation';
  }
  return const {
        'approved': 'Scheduled',
        'scheduled': 'Scheduled',
        'active': 'In progress',
        'overdue': 'Return overdue',
        'return_submitted': 'Return awaiting inspection',
        'completion_pending': 'Completion awaiting review',
        'completed': 'Completed',
        'disputed': 'Issue under review',
      }[rentalStatus ?? bookingStatus] ??
      'See booking details';
}

/// Admin records retain their original status alongside a linked rental summary.
String adminRentalStage(Map record, {required bool booking, DateTime? now}) {
  final rental = booking
      ? (record['rentalSummary'] is Map
          ? record['rentalSummary'] as Map
          : const {})
      : record;
  final handover =
      rental['handover'] is Map ? rental['handover'] as Map : const {};
  final clock = now ?? DateTime.now();
  bool elapsed(Object? value) {
    final date = DateTime.tryParse('$value');
    return date != null && !date.isAfter(clock);
  }

  final pending = booking && record['status'] == 'pending';
  return rentalStageLabel(
    bookingStatus: booking ? record['status'] as String? : null,
    rentalStatus: rental['status'] as String?,
    paymentStatus: record['paymentStatus'] as String?,
    expired: pending &&
        (elapsed(record['expiresAt']) ||
            record['paymentStatus'] == 'unpaid' &&
                elapsed(record['paymentDueAt'])),
    service: (rental['listingType'] ?? record['listingType']) == 'service',
    overdue: rental['overdueInfo'] is Map &&
        rental['overdueInfo']['isOverdue'] == true,
    handoverVersion: handover['version'] as int?,
    receiptStatus: handover['receiptStatus'] as String?,
    reviewNeeded: handover['reviewNeededAt'] != null,
    end: DateTime.tryParse('${rental['endDate']}'),
    now: now,
  );
}
