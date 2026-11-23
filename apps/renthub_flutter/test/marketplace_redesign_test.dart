import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/features/live/live_agreement.dart';
import 'package:renthub_flutter/features/live/marketplace_section.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'booking_case_usability_test.dart' as fixture;
import 'live_checkout_agreement_test.dart' as agreement;

void main() {
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets('document layout preserves terms and history at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final api = agreement.CheckoutApi();
      api.saved['ownerName'] = 'Nur Aisyah with a longer recorded family name';
      final c = LiveRentHubController(api)..profile = agreement.person;
      addTearDown(c.dispose);
      await t.pumpWidget(fixture.host(
          const LiveAgreementPage(bookingId: 'BKG-TEST'),
          controller: c,
          scale: 1.5));
      await t.pumpAndSettle();
      expect(find.text('Test camera'), findsOneWidget);
      expect(find.byType(Card), findsNothing);
      expect(find.text('Care and return'), findsNothing);
      await t.scrollUntilVisible(find.text('Terms and responsibilities'), 300);
      await t.ensureVisible(find.text('Terms and responsibilities'));
      await t.pumpAndSettle();
      await t.tap(find.text('Terms and responsibilities'));
      await t.pumpAndSettle();
      expect(find.text('Care and return'), findsOneWidget);
      expect(find.text('Return the item as agreed.'), findsOneWidget);
      await t.scrollUntilVisible(find.text('Blockchain proof'), 300);
      await t.ensureVisible(find.text('Blockchain proof'));
      await t.pumpAndSettle();
      await t.tap(find.text('Blockchain proof'));
      await t.pumpAndSettle();
      expect(find.text('Blockchain proof is not available for this record.'),
          findsOneWidget);
      expect(t.takeException(), isNull);
    });
  }
  testWidgets('continuous sections preserve list ink, accessibility and taps',
      (t) async {
    var taps = 0;
    await t.pumpWidget(fixture.host(Scaffold(
        body: MarketplaceSection(
            child:
                ListTile(title: const Text('Camera'), onTap: () => taps++)))));
    await t.tap(find.text('Camera'));
    await t.pumpAndSettle();
    expect(taps, 1);
    expect(t.takeException(), isNull);
  });
}
