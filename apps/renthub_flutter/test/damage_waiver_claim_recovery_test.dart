import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/network/user_facing_error.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_dispute_page.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';

class ClaimApi extends ApiClient {
  ClaimApi({this.covered = false, this.existing = false})
      : super('http://example.invalid');
  final bool covered, existing;
  int posts = 0, reads = 0;
  Map<String, dynamic> caseRow() => {
        'publicId': 'RH-DSP-CASE',
        'rentalId': 'RH-RNT-2026-ABC',
        'status': 'under_review',
        'listingType': 'physical',
        'summary': 'Damage reported',
        'damageWaiverCovered': covered,
        if (existing)
          'claim': {
            'publicId': 'RH-CLM-ONE',
            'rentalId': 'RH-RNT-2026-ABC',
            'disputeId': 'RH-DSP-CASE',
            'listingTitle': 'Comic book',
            'amountRequested': 10,
            'status': 'pending',
            'description': 'A repair quote was submitted.'
          }
      };
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (method == 'POST') {
      posts++;
      throw ApiException(409, 'PRIVATE DETAILS',
          code: existing ? 'CLAIM_EXISTS' : 'CLAIM_NOT_COVERED');
    }
    reads++;
    return caseRow();
  }
}

void main() {
  test(
      'missing cover has a specific message, rather than an existing-request warning',
      () {
    final message = UserFacingError.from(
            ApiException(409, 'PRIVATE', code: 'CLAIM_NOT_COVERED'))
        .message;
    expect(message, contains('not selected'));
    expect(message, isNot(contains('conflicts')));
    expect(message, isNot(contains('PRIVATE')));
  });

  for (final existing in [false, true]) {
    test(
        'claim conflict refreshes saved eligibility/history without repeating a write: $existing',
        () async {
      final api = ClaimApi(covered: existing, existing: existing);
      final controller = LiveRentHubController(api);
      addTearDown(controller.dispose);
      const dispute = Dispute('RH-DSP-CASE', 'under_review', 'Damage',
          rentalId: 'RH-RNT-2026-ABC');
      await expectLater(
          controller.submitClaim(
              dispute: dispute,
              description: 'Details of damage and repair.',
              amount: 10,
              evidence: ['evidence://quote']),
          throwsA(isA<ApiException>()));
      expect(api.posts, 1);
      expect(api.reads, 1);
      expect(controller.disputes.single.damageWaiverCovered, existing);
      expect(controller.claims.length, existing ? 1 : 0);
      await controller.loadDisputeCase(dispute.id);
      expect(controller.claims.length, existing ? 1 : 0);
    });
  }

  testWidgets(
      'a stale claim form rechecks coverage before asking for an upload',
      (tester) async {
    tester.view.physicalSize = const Size(390, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final api = ClaimApi();
    final controller = LiveRentHubController(api);
    addTearDown(controller.dispose);
    controller.disputes = const [
      Dispute('RH-DSP-CASE', 'under_review', 'Damage',
          rentalId: 'RH-RNT-2026-ABC')
    ];
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: controller,
        child: MaterialApp(
            theme: AppTheme.light,
            home: const LiveDisputePage(
                rental: Rental('RH-RNT-2026-ABC', 'disputed'), owner: true))));
    await tester.pumpAndSettle();
    final action = find.text('Request damage-waiver review');
    await tester.scrollUntilVisible(action, 200,
        scrollable: find.byType(Scrollable).first);
    await tester.ensureVisible(action);
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Amount (RM)'), '10');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Damage & repair'),
        'The returned comic has a torn cover and needs repair.');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(api.reads, 1);
    expect(api.posts, 0);
    expect(controller.disputes.single.damageWaiverCovered, false);
    final explanation =
        find.text('Damage waiver was not selected for this booking.');
    await tester.scrollUntilVisible(explanation, 100,
        scrollable: find.byType(Scrollable).first);
    expect(explanation, findsOneWidget);
    expect(action, findsNothing);
    expect(tester.takeException(), isNull);
  });

  for (final width in [360.0, 390.0, 1024.0]) {
    testWidgets('an uncovered closed case explains coverage at $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final controller = LiveRentHubController(ClaimApi());
      addTearDown(controller.dispose);
      controller.disputes = const [
        Dispute('RH-DSP-CASE', 'resolved', 'Damage',
            rentalId: 'RH-RNT-2026-ABC', damageWaiverCovered: false)
      ];
      await tester.pumpWidget(ChangeNotifierProvider.value(
          value: controller,
          child: MaterialApp(
              theme: AppTheme.light,
              builder: (context, child) => MediaQuery(
                  data: MediaQuery.of(context)
                      .copyWith(textScaler: const TextScaler.linear(1.5)),
                  child: child!),
              home: const LiveDisputePage(
                  rental: Rental('RH-RNT-2026-ABC', 'completed'),
                  owner: true))));
      await tester.pumpAndSettle();
      final message =
          find.text('Damage waiver was not selected for this booking.');
      await tester.scrollUntilVisible(message, 200,
          scrollable: find.byType(Scrollable).first);
      expect(message, findsOneWidget);
      expect(find.text('Request damage-waiver review'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
