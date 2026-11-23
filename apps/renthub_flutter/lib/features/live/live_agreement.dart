import '../../core/theme/app_theme.dart';
import 'live_appointments.dart';
import 'package:flutter/material.dart';
import 'dart:async';
import 'package:http/http.dart' as http;
import '../../core/network/api_client.dart';
import 'package:provider/provider.dart';
import '../../core/booking/checkout_models.dart';
import '../../core/network/user_facing_error.dart';
import '../../shared/models/domain_models.dart';
import '../renter/booking/booking_flow.dart' show formatDateRange;
import 'live_authenticated_page.dart';
import 'live_booking_charges.dart';
import 'live_renthub_controller.dart';
import 'live_rental_progress.dart' show rentalEventTime;

/// Only retry this read. Never replay checkout or booking writes here.
Future<dynamic> readAgreement(ApiClient api, String path) async {
  for (var attempt = 0; attempt < 2; attempt++) {
    try {
      return await api
          .request('GET', path)
          .timeout(const Duration(seconds: 15));
    } on http.ClientException {
      if (attempt == 1) rethrow;
    } on TimeoutException {
      if (attempt == 1) rethrow;
    }
    await Future<void>.delayed(const Duration(milliseconds: 250));
  }
  throw const FormatException('Agreement unavailable');
}

String agreementStatusLabel(Rental rental) =>
    rental.blockchainStatus == 'confirmed'
        ? 'Rental record saved'
        : 'Supporting record unavailable';
Future<AgreementTerms?> showAgreementTerms(
  BuildContext context, {
  required String listingTitle,
  required String dateRange,
  required String total,
  String listingType = 'physical',
}) =>
    Navigator.push<AgreementTerms>(
        context,
        MaterialPageRoute(
            builder: (_) => LiveAuthenticatedPage(
                child: LiveAgreementPage(
                    listingType: listingType,
                    previewTitle: listingTitle,
                    previewDates: dateRange,
                    previewTotal: total))));
Future<void> showBookingAgreement(
    BuildContext context, String bookingId) async {
  await Navigator.push<void>(
      context,
      MaterialPageRoute(
          builder: (_) => LiveAuthenticatedPage(
              child: LiveAgreementPage(bookingId: bookingId))));
}

Future<void> showBlockchainAgreement(BuildContext context, Rental rental,
        {Booking? booking}) =>
    showBookingAgreement(context, rental.bookingId);

class BookingAgreementDocument {
  const BookingAgreementDocument(
      this.booking,
      this.terms,
      this.renterAcceptedAt,
      this.ownerApprovedAt,
      this.recordStatus,
      this.demonstrationNetwork,
      {this.proof});
  final Booking booking;
  final AgreementTerms? terms;
  final DateTime? renterAcceptedAt, ownerApprovedAt;
  final String recordStatus;
  final bool demonstrationNetwork;
  final BlockchainProof? proof;
  factory BookingAgreementDocument.fromJson(Map<String, dynamic> row) {
    if (row['booking'] is! Map ||
        row['history'] is! Map ||
        row['record'] is! Map) {
      throw const FormatException('Invalid agreement');
    }
    final history = row['history'] as Map, record = row['record'] as Map;
    DateTime? date(dynamic value) =>
        value == null ? null : DateTime.parse(value as String);
    return BookingAgreementDocument(
        Booking.fromJson(Map<String, dynamic>.from(row['booking'])),
        row['terms'] == null
            ? null
            : AgreementTerms.fromJson(Map<String, dynamic>.from(row['terms'])),
        date(history['renterAcceptedAt']),
        date(history['ownerApprovedAt']),
        record['status'] as String? ?? 'unavailable',
        record['demonstrationNetwork'] == true,
        proof: record['proof'] is Map
            ? BlockchainProof.fromJson(
                Map<String, dynamic>.from(record['proof']))
            : null);
  }
}

class BlockchainProof {
  const BlockchainProof(
      this.network, this.state, this.recordedAt, this.references);
  final String network;
  final String? state;
  final DateTime? recordedAt;
  final Map<String, String> references;
  factory BlockchainProof.fromJson(Map<String, dynamic> row) {
    final references = <String, String>{};
    for (final entry in {
      'contractAddress': 'Contract address',
      'deploymentTransactionHash': 'Deployment transaction',
      'lastTransactionHash': 'Latest recorded transaction'
    }.entries) {
      final value = row[entry.key];
      if (value is String &&
          RegExp(entry.key == 'contractAddress'
                  ? r'^0x[a-fA-F0-9]{40}$'
                  : r'^0x[a-fA-F0-9]{64}$')
              .hasMatch(value)) {
        references[entry.value] = value;
      }
    }
    var index = 0;
    for (final value
        in row['signatureTransactionHashes'] as List? ?? const []) {
      if (value is String && RegExp(r'^0x[a-fA-F0-9]{64}$').hasMatch(value)) {
        references['Signature transaction ${++index}'] = value;
      }
    }
    return BlockchainProof(
        row['network'] is String &&
                (row['network'] as String)
                    .toLowerCase()
                    .contains('demonstration')
            ? 'Local test network'
            : row['network'] as String? ?? 'Network not recorded',
        row['recordedState'] as String?,
        DateTime.tryParse('${row['recordedAt'] ?? ''}'),
        references);
  }
}

class LiveAgreementPage extends StatefulWidget {
  const LiveAgreementPage(
      {super.key,
      this.bookingId,
      this.listingType = 'physical',
      this.previewTitle = '',
      this.previewDates = '',
      this.previewTotal = ''});
  final String? bookingId;
  final String listingType, previewTitle, previewDates, previewTotal;
  @override
  State<LiveAgreementPage> createState() => _LiveAgreementPageState();
}

class _LiveAgreementPageState extends State<LiveAgreementPage> {
  AgreementTerms? terms;
  BookingAgreementDocument? document;
  bool loading = true;
  String? error;
  int generation = 0;
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final request = ++generation,
        c = context.read<LiveRentHubController>(),
        account = c.profile?.id;
    bool current() =>
        mounted && request == generation && c.profile?.id == account;
    setState(() {
      loading = true;
      error = null;
    });
    try {
      final api = c.api;
      if (widget.bookingId == null) {
        final value = AgreementTerms.fromJson(Map<String,
            dynamic>.from(await readAgreement(api,
                '/bookings/agreement-terms?listingType=${widget.listingType}')
            as Map));
        if (current()) setState(() => terms = value);
      } else {
        final value = BookingAgreementDocument.fromJson(
            Map<String, dynamic>.from(await readAgreement(
                api, '/bookings/${widget.bookingId}/agreement') as Map));
        if (current()) {
          setState(() {
            document = value;
            terms = value.terms;
          });
        }
      }
    } catch (exception) {
      if (current()) setState(() => error = friendlyError(exception));
    } finally {
      if (current()) setState(() => loading = false);
    }
  }

  String date(DateTime? value, String missing) {
    if (value == null) return missing;
    final local = value.toLocal();
    return '${local.day}/${local.month}/${local.year} at ${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
  }

  Widget section(String title, List<Widget> children) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (title != 'RentHub') ...[
          const Divider(height: 1),
          const SizedBox(height: 20)
        ],
        if (title == 'Terms and responsibilities')
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            initiallyExpanded: widget.bookingId == null,
            title: Text(title, style: Theme.of(context).textTheme.titleMedium),
            children: children,
          )
        else ...[
          Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(color: AppColors.primaryDark)),
          const SizedBox(height: 10),
          ...children,
        ],
      ]));
  @override
  Widget build(BuildContext context) {
    final booking = document?.booking;
    final service = (booking?.listingType ?? widget.listingType) == 'service';
    final status = document?.recordStatus;
    final recordLabel = switch (status) {
      'saved' => 'Rental record saved',
      'awaiting_approval' => 'Record available after Owner approval',
      'booking_record' => 'Service booking record',
      'not_created' => 'No supporting rental record was created',
      _ => 'Supporting record unavailable',
    };
    return Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(
            title: Text(service ? 'Service agreement' : 'Rental agreement')),
        body: SafeArea(
            child: Center(
                child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 760),
                    child: loading
                        ? const Center(child: CircularProgressIndicator())
                        : error != null
                            ? Padding(
                                padding: const EdgeInsets.all(24),
                                child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(error!),
                                      const SizedBox(height: 8),
                                      const Text(
                                          'Your booking has not been changed. Try loading the agreement again.'),
                                      const SizedBox(height: 16),
                                      OutlinedButton(
                                          onPressed: _load,
                                          child: const Text('Retry'))
                                    ]))
                            : ListView(
                                padding: const EdgeInsets.all(16),
                                children: [
                                    section('RentHub', [
                                      if (booking != null) ...[
                                        const SizedBox(height: 12),
                                        Text('Booking ${booking.id}'),
                                        Text('Status: ${booking.status}')
                                      ],
                                      if (booking == null)
                                        const Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text('Review before submitting.'),
                                              SizedBox(height: 8),
                                              Text(
                                                  'Final charges are shown at checkout.'),
                                              SizedBox(height: 8),
                                              Text(
                                                  'Owner approval is required.'),
                                            ]),
                                    ]),
                                    section('Booking details', [
                                      Text(
                                          booking?.listingTitle ??
                                              widget.previewTitle,
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleLarge),
                                      const SizedBox(height: 8),
                                      Text(booking == null
                                          ? widget.previewDates
                                          : formatDateRange(
                                              booking.start, booking.end)),
                                      if (service && booking != null)
                                        Text(
                                            'Scheduled: ${date(booking.start, '')} to ${date(booking.end, '')}'),
                                      if (booking == null)
                                        Text(widget.previewTotal),
                                      if (booking != null) ...[
                                        const SizedBox(height: 12),
                                        _AgreementFacts(booking: booking),
                                        if (!service) ...[
                                          const SizedBox(height: 16),
                                          RentalAppointments(
                                              pickupDate: booking.start,
                                              returnDate: booking.end,
                                              pickup: booking.pickupTime,
                                              returnTime: booking.returnTime),
                                        ],
                                        const SizedBox(height: 16),
                                        LiveBookingCharges(
                                            booking: booking,
                                            showAppointments: false),
                                      ],
                                    ]),
                                    section('Terms and responsibilities', [
                                      if (terms == null)
                                        const Text(
                                            'The accepted wording is unavailable for this historical record. We will not substitute newer terms.'),
                                      for (final term in terms?.sections ??
                                          <AgreementSection>[]) ...[
                                        Text(term.title,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700)),
                                        const SizedBox(height: 4),
                                        Text(term.detail),
                                        const SizedBox(height: 20),
                                      ],
                                    ]),
                                    if (document != null)
                                      section('Acceptance history', [
                                        Text(
                                            'Renter accepted: ${date(document!.renterAcceptedAt, 'No acceptance time recorded')}'),
                                        const SizedBox(height: 12),
                                        Text(
                                            'Owner approved: ${date(document!.ownerApprovedAt, 'Not recorded')}'),
                                        const SizedBox(height: 12),
                                        const Text(
                                            'These are recorded RentHub actions, not handwritten signatures.'),
                                      ]),
                                    if (document != null)
                                      section('Agreement record', [
                                        Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Icon(status == 'saved' ||
                                                      status == 'booking_record'
                                                  ? Icons.receipt_long_outlined
                                                  : Icons.info_outline),
                                              const SizedBox(width: 12),
                                              Expanded(
                                                  child: Text(recordLabel,
                                                      style: const TextStyle(
                                                          fontWeight: FontWeight
                                                              .w700))),
                                            ]),
                                        const SizedBox(height: 12),
                                        Text(service
                                            ? 'RentHub keeps this service booking and its recorded acceptance for review.'
                                            : 'RentHub records rental amounts and status changes to support later review. This does not store or verify the full agreement text.'),
                                        if (status == 'unavailable') ...[
                                          const SizedBox(height: 8),
                                          const Text(
                                              'The booking status shown above is separate from this supporting record. Contact support if you need help.')
                                        ],
                                      ]),
                                    if (widget.bookingId == null)
                                      FilledButton(
                                          onPressed: terms == null
                                              ? null
                                              : () =>
                                                  Navigator.pop(context, terms),
                                          child: const Text(
                                              'I have reviewed these terms')),
                                    if (document != null && !service)
                                      Padding(
                                          padding:
                                              const EdgeInsets.only(top: 12),
                                          child: ExpansionTile(
                                              title: const Text(
                                                  'Blockchain proof'),
                                              leading: const Icon(
                                                  Icons.verified_outlined),
                                              expandedCrossAxisAlignment:
                                                  CrossAxisAlignment.stretch,
                                              childrenPadding:
                                                  const EdgeInsets.all(16),
                                              children: [
                                                const Text(
                                                    'Saved rental record. The full agreement text is not stored here.'),
                                                if (document!.proof == null)
                                                  const Text(
                                                      'Blockchain proof is not available for this record.')
                                                else ...[
                                                  Text(
                                                      document!.proof!.network),
                                                  Text(
                                                      'Recorded state: ${document!.proof!.state ?? 'Not available'}'),
                                                  Text(
                                                      'Recorded: ${rentalEventTime(document!.proof!.recordedAt)}'),
                                                  for (final entry in document!
                                                      .proof!
                                                      .references
                                                      .entries)
                                                    Padding(
                                                        padding:
                                                            const EdgeInsets
                                                                .symmetric(
                                                                vertical: 8),
                                                        child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            children: [
                                                              Text(entry.key),
                                                              SelectableText(
                                                                  entry.value)
                                                            ])),
                                                  if (document!.proof!
                                                      .references.isEmpty)
                                                    const Text(
                                                        'No transaction references were recorded.'),
                                                ],
                                              ])),
                                    if (widget.bookingId != null)
                                      OutlinedButton(
                                          onPressed: () =>
                                              Navigator.pop(context),
                                          child: const Text('Close agreement')),
                                  ])))));
  }
}

class _AgreementFacts extends StatelessWidget {
  const _AgreementFacts({required this.booking});
  final Booking booking;
  @override
  Widget build(BuildContext context) {
    final facts = <String, String>{
      'Renter': booking.renterName.isEmpty
          ? 'Historical name unavailable'
          : booking.renterName,
      'Owner': booking.ownerName.isEmpty
          ? 'Historical name unavailable'
          : booking.ownerName,
      booking.listingType == 'service' ? 'Venue' : 'Arrangement':
          booking.listingType == 'service'
              ? booking.serviceVenue ?? 'Not available'
              : booking.fulfilmentMethod == 'owner_delivery'
                  ? 'Owner delivery'
                  : 'Pickup',
      if (booking.listingType == 'physical' &&
          booking.fulfilmentMethod != 'owner_delivery')
        'Pickup location':
            booking.pickupLocation?.label ?? 'Shared after approval',
      if (booking.deliveryLocation != null)
        'Delivery address': booking.deliveryLocation!.label,
    };
    return LayoutBuilder(builder: (context, bounds) {
      final columns = bounds.maxWidth >= 600 ? 3 : 2;
      final width = (bounds.maxWidth - 16 * (columns - 1)) / columns;
      return Wrap(spacing: 16, runSpacing: 12, children: [
        for (final entry in facts.entries)
          SizedBox(
              width: width,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(entry.key,
                        style: Theme.of(context).textTheme.bodySmall),
                    const SizedBox(height: 4),
                    Text(entry.value,
                        style: const TextStyle(fontWeight: FontWeight.w600)),
                  ])),
      ]);
    });
  }
}
