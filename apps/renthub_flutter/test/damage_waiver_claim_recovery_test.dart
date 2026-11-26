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
  ClaimApi(
      {this.covered = false, this.existing = false, this.loseCoverage = false})
      : super('http://example.invalid');
  final bool covered, existing, loseCoverage;
  int posts = 0, reads = 0;
  Map<String, dynamic> caseRow() => {
        'publicId': 'RH-DSP-CASE',
        'rentalId': 'RH-RNT-2026-ABC',
        'status': 'under_review',
        'listingType': 'physical',
        'summary': 'Damage reported',
        'damageWaiverCovered': covered && (!loseCoverage || reads <= 1),
        'damageWaiverClaimLimit': 50,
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

class LimitClaimApi extends ClaimApi {
  LimitClaimApi(this.limit) : super(covered: true);
  final double limit;
  @override
  Map<String, dynamic> caseRow() =>
      {...super.caseRow(), 'damageWaiverClaimLimit': limit};
}

Future<LiveRentHubController> mountLimitCase(
    WidgetTester tester, LimitClaimApi api,
    {double width = 390}) async {
  await tester.binding.setSurfaceSize(Size(width, 1000));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final controller = LiveRentHubController(api)
    ..disputes = [Dispute.fromJson(api.caseRow())];
  addTearDown(controller.dispose);
  await tester.pumpWidget(ChangeNotifierProvider.value(
      value: controller,
      child: MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!),
          home: const LiveDisputePage(
              rental: Rental('RH-RNT-2026-ABC', 'disputed'), owner: true))));
  await tester.pumpAndSettle();
  return controller;
}

void main() {
  for (final width in [360.0, 390.0]) {
    testWidgets(
        'claim limit rejects one cent over deposit and preserves editable input at $width',
        (tester) async {
      final api = LimitClaimApi(50.25);
      await mountLimitCase(tester, api, width: width);
      final action = find.text('Request damage-waiver review');
      await tester.scrollUntilVisible(action, 200,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Maximum claim: RM 50.25 — booked security deposit'),
          findsWidgets);
      final amount = find.widgetWithText(TextFormField, 'Claim amount (RM)');
      final details = find.widgetWithText(TextFormField, 'Damage & repair');
      await tester.ensureVisible(amount);
      await tester.enterText(amount, '50.26');
      await tester.ensureVisible(details);
      await tester.enterText(details,
          'The returned item needs a repair based on the attached quote.');
      await tester.ensureVisible(find.text('Continue'));
      await tester.tap(find.text('Continue'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Maximum claim is RM 50.25.'), findsOneWidget);
      expect(tester.widget<TextFormField>(amount).controller!.text, '50.26');
      expect(api.posts, 0);
      expect(api.reads, 1);
      for (final value in ['0.01', '50.25']) {
        await tester.ensureVisible(amount);
        await tester.enterText(amount, value);
        expect(tester.state<FormFieldState<String>>(amount).validate(), isTrue);
      }
      await tester.ensureVisible(find.text('Cancel'));
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(api.posts, 0);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'a zero-deposit case explains the limit and keeps normal case access',
      (tester) async {
    final api = LimitClaimApi(0);
    await mountLimitCase(tester, api);
    final explanation = find.textContaining('No security deposit was booked');
    await tester.scrollUntilVisible(explanation, 200,
        scrollable: find.byType(Scrollable).first);
    expect(explanation, findsOneWidget);
    expect(find.text('Request damage-waiver review'), findsNothing);
    expect(find.text('Open conversation'), findsOneWidget);
    expect(api.posts, 0);
    expect(tester.takeException(), isNull);
  });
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
    final api = ClaimApi(covered: true, loseCoverage: true);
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
    expect(find.textContaining('does not change the damage-waiver fee'),
        findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Claim amount (RM)'), '10');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Damage & repair'),
        'The returned comic has a torn cover and needs repair.');
    await tester.tap(find.text('Continue'));
    await tester.pumpAndSettle();
    expect(api.reads, 2);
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
