import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_renter_shell.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/modules/user/controllers/auth_controller.dart';
import 'package:renthub_flutter/modules/user/repositories/auth_repository.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'listing_draft_test.dart' as owner;
import 'listing_detail_date_design_test.dart' as detail;
import 'duplicate_booking_request_test.dart' as booking;

class WaiverBookingApi extends booking.DuplicateApi {
  WaiverBookingApi() : super(false);
  Map<String, dynamic>? submitted;
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (method == 'POST' && path == '/bookings') {
      submitted = Map<String, dynamic>.from(body as Map);
      throw ApiException(
          503, 'Keep the booking form for this isolated UI test');
    }
    return super.request(method, path, body: body);
  }
}

void main() {
  for (final width in [360.0, 390.0]) {
    testWidgets('renter can explicitly opt in beside the total at $width',
        (tester) async {
      await detail.mountDetail(tester, detail.DetailApi(),
          width: width,
          scale: 1.4,
          damageWaiverAvailable: true,
          damageWaiverFee: 7.5);
      final option = find.byKey(const ValueKey('renter-damage-waiver'));
      await tester.scrollUntilVisible(option, 240,
          scrollable: find.byType(Scrollable).first);
      await tester.ensureVisible(option);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(option).value, false);
      expect(find.textContaining('RM 7.50 per booking'), findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(tester.widget<CheckboxListTile>(option).value, true);
      expect(find.text('Estimated total: RM 332.50'), findsOneWidget);
      await tester.tap(option);
      await tester.pumpAndSettle();
      expect(find.text('Estimated total: RM 325.00'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'unavailable waiver is explained; services have no item waiver controls',
      (tester) async {
    await detail.mountDetail(tester, detail.DetailApi());
    final unavailable =
        find.text('Damage waiver is not offered for this item.');
    await tester.scrollUntilVisible(unavailable, 250,
        scrollable: find.byType(Scrollable).first);
    expect(unavailable, findsOneWidget);
    expect(find.byKey(const ValueKey('renter-damage-waiver')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await detail.mountDetail(tester, detail.DetailApi(), service: true);
    expect(unavailable, findsNothing);
    expect(find.byKey(const ValueKey('renter-damage-waiver')), findsNothing);
  });

  testWidgets(
      'Owner can enable waiver and choose a fee when saving an incomplete draft',
      (tester) async {
    final api = owner.DraftApi();
    final controller = LiveRentHubController(api);
    addTearDown(controller.dispose);
    await tester.pumpWidget(owner.app(controller));
    await owner.press(tester, 'Open form');
    await owner.press(tester, 'Offer damage waiver');
    final fee = owner.field('Damage-waiver fee (RM)');
    await tester.ensureVisible(fee);
    await tester.tap(fee);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, 'RM 5'));
    await tester.pumpAndSettle();
    await owner.press(tester, 'Use selection');
    await owner.press(tester, 'Save Draft');
    expect(api.writes.single.$3['damageWaiverAvailable'], true);
    expect(api.writes.single.$3['damageWaiverFee'], 5);
    expect(controller.ownerListings.single.damageWaiverAvailable, true);
    expect(controller.ownerListings.single.damageWaiverFee, 5);
    expect(tester.takeException(), isNull);
  });

  for (final turnOff in [false, true]) {
    testWidgets(
        'editing preserves existing waiver unless deliberately disabled: $turnOff',
        (tester) async {
      final api = owner.DraftApi();
      final controller = LiveRentHubController(api);
      addTearDown(controller.dispose);
      final listing = Listing.fromJson({
        'publicId': 'l-draft',
        'category': 'Devices',
        'status': 'draft',
        'damageWaiverAvailable': true,
        'damageWaiverFee': 7.5
      });
      await tester.pumpWidget(owner.app(controller, listing: listing));
      await owner.press(tester, 'Open form');
      if (turnOff) await owner.press(tester, 'Offer damage waiver');
      await owner.press(tester, 'Save Draft');
      expect(api.writes.single.$1, 'PATCH');
      expect(api.writes.single.$3['damageWaiverAvailable'], !turnOff);
      expect(api.writes.single.$3['damageWaiverFee'], turnOff ? 0 : 7.5);
    });
  }

  testWidgets('service form never sends physical waiver settings',
      (tester) async {
    final api = owner.DraftApi();
    final controller = LiveRentHubController(api);
    addTearDown(controller.dispose);
    await tester.pumpWidget(owner.app(controller, service: true));
    await owner.press(tester, 'Open form');
    expect(find.text('Offer damage waiver'), findsNothing);
    await owner.press(tester, 'Save Draft');
    expect(api.writes.single.$3.containsKey('damageWaiverAvailable'), false);
    expect(api.writes.single.$3.containsKey('damageWaiverFee'), false);
  });

  for (final selected in [false, true]) {
    testWidgets('booking submission carries the renter choice: $selected',
        (tester) async {
      await tester.binding.setSurfaceSize(const Size(390, 1000));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final api = WaiverBookingApi();
      final user = User.fromJson(api.profile);
      final auth = AuthController(MockAuthRepository())..user = user;
      final controller = LiveRentHubController(api)..syncSession(user);
      addTearDown(auth.dispose);
      addTearDown(controller.dispose);
      await tester.pumpWidget(MultiProvider(
          providers: [
            ChangeNotifierProvider.value(value: auth),
            ChangeNotifierProvider.value(value: controller)
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: LiveBookingPage(
                  listing: const Listing(
                      id: 'l-camera',
                      ownerId: 'owner',
                      title: 'Camera',
                      category: 'Devices',
                      dailyPrice: 75,
                      damageWaiverAvailable: true,
                      damageWaiverFee: 7.5,
                      fulfilmentMethods: ['pickup']),
                  onSubmitted: () {}))));
      await tester.pumpAndSettle();
      await booking.chooseAppointments(tester);
      if (selected) {
        await booking.tapText(tester, 'Add damage waiver (optional)');
      }
      await booking.tapText(tester, 'Review');
      await booking.tapText(tester, 'I have reviewed these terms');
      await booking.tapText(
          tester, 'I reviewed and accept the booking agreement.');
      await booking.tapText(tester, 'Continue to checkout');
      await booking.tapText(tester, 'Continue');
      expect(api.submitted?['damageWaiverSelected'], selected);
      expect(api.submitted!.containsKey('damageWaiverFee'), false);
      expect(api.payments, 0);
      expect(tester.takeException(), isNull);
    });
  }
}
