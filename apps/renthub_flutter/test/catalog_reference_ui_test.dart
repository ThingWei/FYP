import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_catalog_picker.dart';
import 'package:renthub_flutter/features/live/live_owner_shell.dart';
import 'package:renthub_flutter/features/live/live_price_suggestion.dart';
import 'package:renthub_flutter/features/live/live_pricing_references.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';

class ReferenceApi extends PricingReferenceApi {
  ReferenceApi() : super(ApiClient('http://example.invalid'));
  bool hasRecords = true, failDeactivate = false;
  int deactivations = 0;
  final observation = <String, dynamic>{
    'publicId': 'pr-example',
    'category': 'Devices',
    'subcategory': 'Cameras',
    'brand': 'Canon',
    'productModel': 'EOS R50',
    'quotedAmount': 65,
    'rentalDurationDays': 1,
    'sourceName': 'Reviewed source',
    'sourceUrl': 'https://example.com/rental',
    'observedAt': '2026-10-10',
    'packageNotes': 'Body only',
    'canonicalProductId': null,
    'active': true
  };
  @override
  Future<Map<String, dynamic>> sources() async =>
      {'sources': [], 'coverage': []};
  @override
  Future<Map<String, dynamic>> list(int page) async => {
        'items': hasRecords ? [observation] : [],
        'total': hasRecords ? 1 : 0
      };
  @override
  Future<Map<String, dynamic>> detail(String id) async =>
      {'record': observation};
  @override
  Future<void> deactivate(String id) async {
    deactivations++;
    if (failDeactivate) throw ApiException(503, 'private server path');
    observation['active'] = false;
  }
}

Future<void> press(WidgetTester tester, String text) async {
  if (text == 'How this estimate was calculated') {
    final help = find.byTooltip('About $text');
    await tester.ensureVisible(help);
    await tester.pumpAndSettle();
    await tester.tap(help);
    await tester.pumpAndSettle();
    return;
  }
  if (find.text(text).evaluate().isEmpty) {
    await tester.scrollUntilVisible(find.text(text), 180,
        scrollable: find.byType(Scrollable).first, maxScrolls: 40);
    await tester.pumpAndSettle();
  }
  final dialogTarget =
      find.descendant(of: find.byType(AlertDialog), matching: find.text(text));
  final target = dialogTarget.evaluate().isNotEmpty
      ? dialogTarget.last
      : find.text(text).last;
  for (var attempt = 0; attempt < 3; attempt++) {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
    if (target.hitTestable().evaluate().isNotEmpty) break;
  }
  for (var attempt = 0;
      attempt < 12 && target.hitTestable().evaluate().isEmpty;
      attempt++) {
    final y = tester.getCenter(target).dy;
    await tester.drag(
        find.byType(Scrollable).first, Offset(0, y > 0 ? -240 : 240));
    await tester.pumpAndSettle();
  }
  await tester.tap(target);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('picker loads an initial page and ignores stale searches',
      (tester) async {
    final queries = <String>[];
    final old = Completer<List<Map<String, dynamic>>>();
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: CatalogPicker(
                title: 'Choose a brand',
                labelKey: 'brand',
                load: (query) async {
                  queries.add(query);
                  if (query == 'ap') return old.future;
                  return [
                    {'brand': query.isEmpty ? 'Apple' : 'Samsung'}
                  ];
                }))));
    await tester.pumpAndSettle();
    expect(queries, ['']);
    expect(find.text('Apple'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'a');
    await tester.pump(const Duration(milliseconds: 450));
    expect(queries, ['']);
    await tester.enterText(find.byType(TextField), 'ap');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.enterText(find.byType(TextField), 'sa');
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
    old.complete([
      {'brand': 'Stale Apple'}
    ]);
    await tester.pumpAndSettle();
    expect(find.text('Samsung'), findsOneWidget);
    expect(find.text('Stale Apple'), findsNothing);
  });

  for (final width in [360.0, 390.0, 1024.0]) {
    testWidgets(
        'picker failure and manual entry remain accessible at width $width',
        (tester) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      Map<String, dynamic>? result;
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.4)),
              child: child!),
          home: Builder(
              builder: (context) => Scaffold(
                  body: TextButton(
                      onPressed: () async {
                        result = await showCatalogPicker(context,
                            title: 'Choose an author or publisher',
                            labelKey: 'brand',
                            load: (_) async => throw ApiException(
                                503, 'private technical details'));
                      },
                      child: const Text('Open'))))));
      await press(tester, 'Open');
      expect(find.text('Try again'), findsOneWidget);
      expect(find.textContaining('private technical'), findsNothing);
      await press(tester, 'Enter manually');
      expect(result?['_manual'], true);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('switching catalogue/manual modes preserves saved product text',
      (tester) async {
    final controller =
        LiveRentHubController(ApiClient('http://example.invalid'));
    addTearDown(controller.dispose);
    final listing = Listing.fromJson({
      'publicId': 'l-test',
      'title': 'My phone',
      'category': 'Devices',
      'subcategory': 'Smartphones',
      'brand': 'Custom maker',
      'productModel': 'Personal model',
      'productMatchType': 'manual_entry',
      'condition': 'Excellent',
      'dailyPrice': 90,
      'location': 'Kuala Lumpur',
      'images': []
    });
    await tester.pumpWidget(ChangeNotifierProvider.value(
        value: controller,
        child: MaterialApp(
            home: LiveListingForm(isService: false, listing: listing))));
    await press(tester, 'Choose from the catalogue');
    expect(
        tester
            .widget<TextFormField>(find.widgetWithText(
                TextFormField, 'Brand / maker',
                skipOffstage: false))
            .controller!
            .text,
        'Custom maker');
    await press(tester, 'Enter brand manually');
    expect(
        tester
            .widget<TextFormField>(find.widgetWithText(TextFormField, 'Model',
                skipOffstage: false))
            .controller!
            .text,
        'Personal model');
  });

  testWidgets(
      'price explanation distinguishes advertisements from platform rentals',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LivePriceSuggestion(
                    suggestion: PriceSuggestionView({
                      'available': true,
                      'suggested_daily_price': 65,
                      'evidence': {
                        'marketplace_active_listing_count': 2,
                        'external_asking_price_count': 3,
                        'historical_rental_count': 1
                      }
                    }),
                    onUse: () {},
                    onRetry: null)))));
    await press(tester, 'How this estimate was calculated');
    expect(
        find.textContaining(
            'Based on 2 RentHub listings, 3 advertised prices, 1 rental record.'),
        findsOneWidget);
    expect(
        find.textContaining(
            'Advertised prices may differ from the final rental price.'),
        findsOneWidget);
  });
}
