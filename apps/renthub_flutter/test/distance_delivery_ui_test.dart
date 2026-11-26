import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_delivery_quote.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/widgets/renthub_quick_action_bar.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'listing_draft_test.dart' as owner;

Map<String, dynamic> destination(String name) => {
      'displayAddress': name,
      'coordinates': {'latitude': 3.19, 'longitude': 101.75}
    };
Map<String, dynamic> quote({num total = 17, num km = 8}) => {
      'quoteId': 'DQ-${'a' * 32}',
      'expiresAt':
          DateTime.now().add(const Duration(minutes: 10)).toIso8601String(),
      'mode': 'distance',
      'scope': 'dropoff_only',
      'baseFee': 5,
      'perKm': 1.5,
      'distanceCharge': total - 5,
      'distanceKm': km,
      'total': total,
      'currency': 'MYR'
    };

class QuoteApi extends ApiClient {
  QuoteApi() : super('https://example.invalid');
  final List<Map<String, dynamic>> calls = [];
  final List<Completer<Map<String, dynamic>>> pending = [];
  bool fail = false;
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    calls.add(Map<String, dynamic>.from(body as Map));
    if (fail) throw ApiException(409, 'PRIVATE', code: 'DELIVERY_OUT_OF_RANGE');
    if (pending.isNotEmpty) return pending.removeAt(0).future;
    return quote();
  }
}

class QuoteController extends LiveRentHubController {
  QuoteController(super.api);
  void changeAccount() {
    profile = const User(
        id: 'new-renter',
        email: 'new@example.test',
        name: 'New renter',
        roles: {UserRole.renter});
    notifyListeners();
  }
}

final previewKey = GlobalKey();
Future<void> capture(WidgetTester tester, String name) async {
  if (!const bool.fromEnvironment('CAPTURE_UI')) return;
  await tester.runAsync(() async {
    final image = await (previewKey.currentContext!.findRenderObject()
            as RenderRepaintBoundary)
        .toImage();
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('build/ui-checks/delivery-$name.png');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(data!.buffer.asUint8List());
  });
}

Widget root(LiveRentHubController c, Widget child, {double scale = 1}) =>
    ChangeNotifierProvider.value(
        value: c,
        child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!),
            home: RepaintBoundary(
                key: previewKey,
                child: Scaffold(
                    body: SingleChildScrollView(
                        child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: child))))));
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    if (!const bool.fromEnvironment('CAPTURE_UI')) return;
    for (final font in {
      'Inter': 'assets/fonts/inter/InterVariable.ttf',
      'MaterialIcons': 'fonts/MaterialIcons-Regular.otf'
    }.entries) {
      await (FontLoader(font.key)..addFont(rootBundle.load(font.value))).load();
    }
  });
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets('compact quick actions fit and preserve callbacks at $width',
        (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final c = LiveRentHubController(QuoteApi());
      addTearDown(c.dispose);
      var taps = 0;
      for (final scale in [1.0, 1.6]) {
        await t.pumpWidget(root(
            c,
            RentHubQuickActionBar(children: [
              for (final label in ['Chat', 'Location', 'Owner', 'Agreement'])
                RentHubQuickAction(
                    label: label,
                    icon: Icons.info_outline,
                    onPressed: () => taps++)
            ]),
            scale: scale));
        await t.pumpAndSettle();
        for (final label in ['Chat', 'Location', 'Owner', 'Agreement']) {
          final button = find.widgetWithText(TextButton, label);
          expect(t.getSize(button).height, greaterThanOrEqualTo(48));
          expect(t.getSize(button).width, greaterThanOrEqualTo(48));
          await t.tap(button);
        }
        expect(t.takeException(), isNull);
        await capture(t, 'actions-${width.toInt()}-$scale');
      }
      expect(taps, 8);
    });
    testWidgets('road delivery breakdown stays readable at $width', (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final c = LiveRentHubController(QuoteApi());
      addTearDown(c.dispose);
      await t.pumpWidget(root(
          c,
          DeliveryQuotePanel(
              listingId: 'l-item',
              destination: destination('Chosen address'),
              onChanged: (_) {}),
          scale: 1.5));
      await t.pumpAndSettle();
      expect(find.text('Road route: 8.0 km'), findsOneWidget);
      expect(find.text('RM 17.00'), findsOneWidget);
      expect(t.takeException(), isNull);
      await capture(t, 'quote-${width.toInt()}');
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
      'missing destination sends no route lookup; failures remain retryable',
      (t) async {
    final api = QuoteApi()..fail = true;
    final controller = LiveRentHubController(api);
    addTearDown(controller.dispose);
    await t.pumpWidget(root(
        controller,
        DeliveryQuotePanel(
            listingId: 'l-item', destination: null, onChanged: (_) {})));
    await t.pumpAndSettle();
    expect(api.calls, isEmpty);
    await t.pumpWidget(root(
        controller,
        DeliveryQuotePanel(
            listingId: 'l-item',
            destination: destination('Chosen'),
            onChanged: (_) {})));
    await t.pumpAndSettle();
    expect(find.textContaining('outside the Owner'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    api.fail = false;
    await t.tap(find.text('Check delivery fee'));
    await t.pumpAndSettle();
    expect(find.text('RM 17.00'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
      'changing destination discards a late earlier quote and expires the selected fee',
      (t) async {
    final api = QuoteApi();
    final first = Completer<Map<String, dynamic>>(),
        second = Completer<Map<String, dynamic>>();
    api.pending.addAll([first, second]);
    final c = LiveRentHubController(api);
    addTearDown(c.dispose);
    String name = 'First';
    late StateSetter update;
    Map<String, dynamic>? selected;
    await t.pumpWidget(root(c, StatefulBuilder(builder: (context, setState) {
      update = setState;
      return DeliveryQuotePanel(
          listingId: 'l-item',
          destination: destination(name),
          onChanged: (value) => selected = value);
    })));
    await t.pump();
    update(() => name = 'Second');
    await t.pump();
    await t.pump();
    second.complete(quote(total: 9.5, km: 3));
    await t.pumpAndSettle();
    first.complete(quote());
    await t.pumpAndSettle();
    expect(selected?['total'], 9.5);
    expect(find.text('RM 9.50'), findsOneWidget);
    expect(find.text('RM 17.00'), findsNothing);
    expect(api.calls.last['deliveryLocation']['displayAddress'], 'Second');
    await t.pump(const Duration(minutes: 11));
    await t.pumpAndSettle();
    expect(selected, isNull);
    expect(find.textContaining('quote expired'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('account changes remove the previous delivery quote', (t) async {
    final c = QuoteController(QuoteApi());
    addTearDown(c.dispose);
    Map<String, dynamic>? selected;
    await t.pumpWidget(root(
        c,
        DeliveryQuotePanel(
            listingId: 'l-item',
            destination: destination('Chosen'),
            onChanged: (value) => selected = value)));
    await t.pumpAndSettle();
    expect(selected, isNotNull);
    c.changeAccount();
    await t.pumpAndSettle();
    expect(selected, isNull);
    expect(find.text('RM 17.00'), findsNothing);
    expect(
        find.text('Check the delivery fee for this account.'), findsOneWidget);
    await t.pumpWidget(const SizedBox.shrink());
  });
  testWidgets('incomplete breakdowns show a readable fallback', (t) async {
    final c = LiveRentHubController(QuoteApi());
    addTearDown(c.dispose);
    await t.pumpWidget(
        root(c, DeliveryFeeBreakdown(value: {...quote(), 'baseFee': null})));
    expect(find.text('Delivery details unavailable.'), findsOneWidget);
    expect(t.takeException(), isNull);
  });
  for (final distance in [false, true]) {
    testWidgets(
        'Owner reopens ${distance ? 'distance' : 'legacy fixed'} delivery without reinterpreting its price',
        (t) async {
      final api = owner.DraftApi();
      final c = LiveRentHubController(api);
      addTearDown(c.dispose);
      final listing = Listing.fromJson({
        'publicId': 'l-draft',
        'category': 'Devices',
        'status': 'draft',
        'fulfilmentMethods': ['pickup', 'owner_delivery'],
        'deliveryFee': 12,
        if (distance)
          'deliveryPricing': {
            'mode': 'distance',
            'baseFee': 4,
            'perKm': 1.25,
            'maxDistanceKm': 25,
            'scope': 'dropoff_only'
          }
      });
      await t.pumpWidget(owner.app(c, listing: listing));
      await owner.press(t, 'Open form');
      await owner.press(t, 'Save Draft');
      final data = api.writes.single.$3;
      if (distance) {
        expect(data['deliveryPricing']['baseFee'], 4);
        expect(data['deliveryPricing']['perKm'], 1.25);
        expect(data['deliveryPricing']['maxDistanceKm'], 25);
      } else {
        expect(data['deliveryPricing'], isNull);
        expect(data['deliveryFee'], 12);
      }
    });
  }
}
