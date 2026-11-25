import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/admin_design.dart';
import 'package:renthub_flutter/features/live/live_price_sources.dart';
import 'package:renthub_flutter/features/live/live_pricing_references.dart';
import 'catalog_reference_ui_test.dart' as references;
import 'price_sources_ui_test.dart' as sources;

class _WaitingApi extends ApiClient {
  _WaitingApi() : super('http://example.invalid');
  @override
  Future<dynamic> request(String method, String path, {Object? body}) =>
      Completer<dynamic>().future;
  @override
  Future<Map<String, dynamic>> requestEnvelope(String method, String path,
          {Object? body}) =>
      Completer<Map<String, dynamic>>().future;
}

class SourceListApi extends sources.SourcesApi {
  @override
  Future<Map<String, dynamic>> sources() async {
    final data = await super.sources();
    return {
      ...data,
      'sources': [
        for (var i = 0; i < 11; i++)
          {
            ...(data['sources'] as List).last as Map,
            'sourceId': 'source-$i',
            'name': i == 0 ? 'RENTISM' : 'Source $i',
            'domains': i == 0
                ? [
                    'Smartphones',
                    'Cameras',
                    'Audio',
                    'Other devices',
                    'Event equipment'
                  ]
                : ['Computers'],
            'acceptedCount': i == 0 ? 245 : i,
            'status': 'success',
            'errorCode': null,
          }
      ]
    };
  }
}

void main() {
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets(
        '11 sources share full row width without import controls at $width',
        (t) async {
      t.view.physicalSize = Size(width, 1000);
      t.view.devicePixelRatio = 1;
      addTearDown(t.view.resetPhysicalSize);
      addTearDown(t.view.resetDevicePixelRatio);
      final api = SourceListApi();
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: const TextScaler.linear(1.5)),
              child: child!),
          home: LivePricingReferencesPage(api: api)));
      await t.pumpAndSettle();
      expect(find.text('Price sources (11)'), findsOneWidget);
      expect(find.text('Import prices from a file'), findsNothing);
      expect(find.text('Choose CSV'), findsNothing);
      expect(find.text('Get blank CSV'), findsNothing);
      expect(find.byType(ExpansionTile), findsNothing);
      final first =
          t.getRect(find.byKey(const ValueKey('price-source-row-source-0')));
      for (final i in [1, 5, 10]) {
        final row =
            t.getRect(find.byKey(ValueKey('price-source-row-source-$i')));
        expect(row.left, closeTo(first.left, .1));
        expect(row.width, closeTo(first.width, .1));
      }
      final surface = find.ancestor(
          of: find.byType(LivePriceSourcesPanel),
          matching: find.byType(ConstrainedBox));
      expect(surface, findsWidgets);
      expect(first.width, greaterThan(width - 100));
      expect(find.text('245 prices'), findsOneWidget);
      expect(api.changes, 0);
      expect(api.syncs, 0);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('source page size and numbered pages retain all 11 sources',
      (t) async {
    t.view.physicalSize = const Size(1440, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.view.resetDevicePixelRatio);
    final api = SourceListApi();
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: LivePriceSourcesPanel(api: api)))));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('admin-page-size-20')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const ValueKey('admin-page-size-20')));
    await t.pumpAndSettle();
    await t.tap(find.text('10').last);
    await t.pumpAndSettle();
    expect(
        find.byKey(const ValueKey('price-source-row-source-10')), findsNothing);
    await t.ensureVisible(find.byTooltip('Next page'));
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Next page'));
    await t.pumpAndSettle();
    expect(find.byKey(const ValueKey('price-source-row-source-10')),
        findsOneWidget);
    expect(find.text('Showing 11\u201311 of 11 records'), findsOneWidget);
    expect(api.changes, 0);
  });

  for (final fail in [false, true]) {
    testWidgets(
        'saved-price deactivation keeps confirmation and visible failures: $fail',
        (t) async {
      final api = references.ReferenceApi()..failDeactivate = fail;
      await t
          .pumpWidget(MaterialApp(home: LivePricingReferencesPage(api: api)));
      await t.pumpAndSettle();
      await references.press(t, 'View details');
      await references.press(t, 'Deactivate');
      expect(api.deactivations, 0);
      await references.press(t, 'Cancel');
      expect(api.deactivations, 0);
      await references.press(t, 'Deactivate');
      await references.press(t, 'Deactivate');
      expect(api.deactivations, 1);
      if (fail) {
        expect(
            find.text('Price reference could not be updated'), findsOneWidget);
        expect(find.textContaining('private server path'), findsNothing);
        expect(api.observation['active'], isTrue);
      } else {
        expect(api.observation['active'], isFalse);
      }
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('saved prices and source reads retain bounded timeouts',
      (t) async {
    final api = PricingReferenceApi(_WaitingApi());
    Object? listError, sourceError;
    unawaited(api.list(1).catchError((Object e) {
      listError = e;
      return <String, dynamic>{};
    }));
    unawaited(api.sources().catchError((Object e) {
      sourceError = e;
      return <String, dynamic>{};
    }));
    await t.pump(PricingReferenceApi.readTimeout + const Duration(seconds: 1));
    expect(listError, isA<TimeoutException>());
    expect(sourceError, isA<TimeoutException>());
  });

  testWidgets('empty saved-price guidance points to sources', (t) async {
    final api = references.ReferenceApi()..hasRecords = false;
    await t.pumpWidget(MaterialApp(home: LivePricingReferencesPage(api: api)));
    await t.pumpAndSettle();
    expect(find.text('Check the price sources below for available updates.'),
        findsOneWidget);
    expect(find.byType(AdminSurface), findsWidgets);
    expect(find.textContaining('import a reviewed file'), findsNothing);
  });
}
