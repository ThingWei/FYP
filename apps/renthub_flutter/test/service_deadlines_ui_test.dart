import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/booking/dispute_eligibility.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/core/utils/rental_stage.dart';
import 'package:renthub_flutter/features/live/live_agreement.dart';
import 'package:renthub_flutter/features/live/live_appointments.dart';
import 'package:renthub_flutter/features/renter/booking/booking_flow.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'live_checkout_agreement_test.dart' as fixtures;

class ServiceProofApi extends fixtures.CheckoutApi {
  ServiceProofApi() {
    saved.addAll({
      'listingType': 'service',
      'listingTitle': 'Photography session',
      'status': 'approved',
      'startDate': '2026-11-25T15:00:00Z',
      'endDate': '2026-11-25T17:00:00Z',
    });
  }
  String state = 'not_recorded';
  int proofWrites = 0;
  bool failRefresh = false;
  bool loseWriteResponse = false;
  Completer<Map<String, dynamic>>? proofResponse;
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path.endsWith('/agreement/proof')) {
      proofWrites++;
      state = 'pending';
      if (proofResponse != null) return proofResponse!.future;
      if (loseWriteResponse) throw ApiException(503, 'PRIVATE response lost');
      return document();
    }
    if (path.endsWith('/agreement')) {
      if (failRefresh) throw ApiException(503, 'PRIVATE provider details');
      return document();
    }
    return super.request(method, path, body: body);
  }

  Map<String, dynamic> document() => {
        'booking': saved,
        'terms': {
          'version': 'renthub-service-v3',
          'title': 'Service booking agreement',
          'sections': [
            {'title': 'Service and venue', 'detail': 'Attend as agreed.'}
          ]
        },
        'history': {
          'renterAcceptedAt': '2026-11-24T01:00:00Z',
          'ownerApprovedAt': '2026-11-24T02:00:00Z'
        },
        'record': {
          'status': state == 'recorded' ? 'saved' : 'booking_record',
          'proofState': state,
          'canRecordProof': state == 'not_recorded',
          'proof': state != 'recorded'
              ? null
              : {
                  'contractAddress': '0x${'1' * 40}',
                  'lastTransactionHash': '0x${'2' * 64}',
                  'digest': '0x${'3' * 64}',
                  'recordedState': 'agreement_recorded',
                  'network': 'Local blockchain',
                  'recordedAt': '2026-11-25T15:00:00Z',
                }
        }
      };
}

void main() {
  test(
      'service reasons depend on participant role; shared overdue labels agree',
      () {
    const rental = Rental('service', 'active', listingType: 'service');
    expect(allowedDisputeCategories(rental, owner: true),
        ['cancellation', 'communication', 'other']);
    expect(allowedDisputeCategories(rental, owner: false),
        containsAll(['service_quality', 'non_delivery', 'scope_mismatch']));
    expect(rentalStageLabel(rentalStatus: 'active', overdue: true),
        'Return overdue');
    expect(
        rentalStageLabel(rentalStatus: 'active', service: true, overdue: true),
        'In progress');
    expect(
        adminRentalStage({
          'status': 'active',
          'listingType': 'physical',
          'overdueInfo': {'isOverdue': true}
        }, booking: false),
        'Return overdue');
  });

  test('overnight service dates use the same local end date as the schedule',
      () {
    final start = DateTime.utc(2026, 11, 25, 15);
    final end = DateTime.utc(2026, 11, 25, 17);
    expect(formatDateRange(start, end, service: true),
        '25 Nov 2026 – 26 Nov 2026');
    expect(serviceAppointmentText(start), '25 Nov 2026, 11:00 pm');
    expect(serviceAppointmentText(end), '26 Nov 2026, 1:00 am');
    expect(serviceAppointmentText(DateTime.utc(2026, 11, 24, 16, 30)),
        '25 Nov 2026, 12:30 am');
    expect(
        formatDateRange(DateTime.utc(2026, 11, 25), DateTime.utc(2026, 11, 25)),
        '25 Nov 2026 – 25 Nov 2026');
  });

  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets('service schedule and proof fit $width at larger text',
        (tester) async {
      tester.view.physicalSize = Size(width, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final api = ServiceProofApi();
      await fixtures.mount(tester, api,
          page: const LiveAgreementPage(bookingId: 'BKG-TEST'), textScale: 1.5);
      expect(find.text('25 Nov 2026 – 26 Nov 2026'), findsOneWidget);
      expect(find.text('Starts: 25 Nov 2026, 11:00 pm'), findsOneWidget);
      expect(find.text('Ends: 26 Nov 2026, 1:00 am'), findsOneWidget);
      expect(api.proofWrites, 0);
      await fixtures.tapVisible(tester, 'Blockchain proof');
      await fixtures.tapVisible(tester, 'Record proof');
      expect(api.proofWrites, 1);
      expect(find.text('Recording agreement proof…'), findsOneWidget);
      api.state = 'recorded';
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      expect(api.proofWrites, 1);
      expect(find.text('Agreement hash'), findsOneWidget);
      expect(find.textContaining('Signature transaction'), findsNothing);
      expect(tester.takeException(), isNull);
      api.failRefresh = true;
      await fixtures.tapVisible(tester, 'Refresh proof');
      expect(find.text('Could not refresh proof. Try again.'), findsOneWidget);
      expect(find.text('Agreement hash'), findsOneWidget);
      expect(find.textContaining('PRIVATE'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets(
      'uncertain proof submission reconciles without repeating the write',
      (tester) async {
    final api = ServiceProofApi()..loseWriteResponse = true;
    await fixtures.mount(tester, api,
        page: const LiveAgreementPage(bookingId: 'BKG-TEST'));
    await fixtures.tapVisible(tester, 'Blockchain proof');
    await fixtures.tapVisible(tester, 'Record proof');
    expect(api.proofWrites, 1);
    expect(find.text('Recording agreement proof…'), findsOneWidget);
    expect(find.text('Record proof'), findsNothing);
    expect(find.textContaining('PRIVATE'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'a delayed proof response cannot restore the agreement after logout',
      (tester) async {
    final response = Completer<Map<String, dynamic>>();
    final api = ServiceProofApi()..proofResponse = response;
    final auth = await fixtures.mount(tester, api,
        page: const LiveAgreementPage(bookingId: 'BKG-TEST'));
    await fixtures.tapVisible(tester, 'Blockchain proof');
    await fixtures.tapVisible(tester, 'Record proof');
    expect(api.proofWrites, 1);
    auth.user = null;
    auth.notifyListeners();
    await tester.pumpAndSettle();
    api.state = 'recorded';
    response.complete(api.document());
    await tester.pumpAndSettle();
    expect(find.text('Sign in required'), findsOneWidget);
    expect(find.text('Photography session'), findsNothing);
    expect(find.text('Agreement hash'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('service schedule works without a booking form', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: ServiceSchedule(
                start: DateTime.utc(2026, 11, 25, 15),
                end: DateTime.utc(2026, 11, 25, 17)))));
    expect(find.text('Ends: 26 Nov 2026, 1:00 am'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
