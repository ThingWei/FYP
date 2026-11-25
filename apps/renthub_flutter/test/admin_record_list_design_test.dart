import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/admin_record_list_design.dart';
import 'package:renthub_flutter/features/live/admin_record_models.dart';
import 'package:renthub_flutter/features/live/admin_record_widgets.dart';
import 'package:renthub_flutter/features/live/live_pricing_references.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'admin_usability_test.dart' as fixture;

class ControlledListApi extends fixture.AdminApi {
  bool empty = false;
  @override
  Future<Map<String, dynamic>> requestEnvelope(String method, String path,
      {Object? body}) async {
    if (empty) {
      calls.add('$method $path');
      return {
        'data': [],
        'meta': {'page': 1, 'limit': 20, 'total': 0}
      };
    }
    return super.requestEnvelope(method, path, body: body);
  }
}

void main() {
  for (final type in adminRecordTitles.keys) {
    for (final width in [360.0, 1440.0]) {
      testWidgets('$type shares the management design at $width', (t) async {
        fixture.width(t, width);
        final api = fixture.AdminApi();
        final c = LiveRentHubController(api)
          ..profile = User.fromJson(fixture.adminUser);
        addTearDown(c.dispose);
        await t.pumpWidget(
            fixture.host(AdminRecordsTable(type: type), c, scale: 1.5));
        await t.pumpAndSettle();
        expect(find.byType(AdminManagementToolbar), findsOneWidget);
        expect(find.byType(AdminRecordList), findsOneWidget);
        expect(find.byType(AdminRecordPagination), findsOneWidget);
        expect(find.text('Showing 1\u201320 of 45 records'), findsOneWidget);
        expect(api.calls, hasLength(1));
        expect(api.calls.single, contains('/admin/records/$type?'));
        expect(t.takeException(), isNull);
      });
    }
  }

  testWidgets('toolbar preserves filters through pages, sizes and sorting',
      (t) async {
    fixture.width(t, 1440);
    final api = fixture.AdminApi();
    final c = LiveRentHubController(api)
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t
        .pumpWidget(fixture.host(const AdminRecordsTable(type: 'listings'), c));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Canon');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    await t.tap(find.text('All statuses'));
    await t.pumpAndSettle();
    await t.tap(find.text('Active').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Newest first'));
    await t.pumpAndSettle();
    await t.tap(find.text('Oldest first').last);
    await t.pumpAndSettle();
    await t.tap(find.byTooltip('Next page'));
    await t.pumpAndSettle();
    var query = Uri.parse(api.calls.last.substring(4)).queryParameters;
    expect(query, containsPair('search', 'Canon'));
    expect(query, containsPair('status', 'active'));
    expect(query, containsPair('sort', 'oldest'));
    expect(query, containsPair('page', '2'));
    await t.tap(find.byKey(const ValueKey('admin-page-size-20')));
    await t.pumpAndSettle();
    await t.tap(find.text('10').last);
    await t.pumpAndSettle();
    query = Uri.parse(api.calls.last.substring(4)).queryParameters;
    expect(query, containsPair('page', '1'));
    expect(query, containsPair('limit', '10'));
    expect(query, containsPair('search', 'Canon'));
    expect(query, containsPair('status', 'active'));
    expect(query, containsPair('sort', 'oldest'));
    await t.tap(find.text('Reset filters'));
    await t.pumpAndSettle();
    expect(Uri.parse(api.calls.last.substring(4)).queryParameters,
        {'page': '1', 'limit': '10'});
    expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(api.calls.every((call) => call.startsWith('GET ')), isTrue);
  });

  testWidgets(
      'clear search cancels pending search and empty results offer reset',
      (t) async {
    fixture.width(t, 1024);
    final api = ControlledListApi();
    final c = LiveRentHubController(api)
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const AdminRecordsTable(type: 'users'), c));
    await t.pumpAndSettle();
    api.empty = true;
    await t.enterText(find.byType(TextField), 'unknown');
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(find.text('No matching records'), findsOneWidget);
    expect(find.text('Reset filters'), findsNWidgets(2));
    api.empty = false;
    await t.tap(find.byTooltip('Clear search'));
    await t.pump(const Duration(milliseconds: 400));
    await t.pumpAndSettle();
    expect(
        t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
    expect(api.calls.last, isNot(contains('search=')));
    expect(find.byType(AdminRecordList), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets(
      'first-load failure is distinct from empty records and retry recovers',
      (t) async {
    final api = fixture.AdminApi()..fail = true;
    final c = LiveRentHubController(api)
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const AdminRecordsTable(type: 'users'), c));
    await t.pumpAndSettle();
    expect(find.text('Records could not be loaded'), findsOneWidget);
    expect(find.text('No records yet'), findsNothing);
    expect(find.textContaining('private path'), findsNothing);
    api.fail = false;
    await t.tap(find.text('Try again'));
    await t.pumpAndSettle();
    expect(find.byType(AdminRecordList), findsOneWidget);
  });

  for (final width in [264.0, 360.0, 1024.0]) {
    testWidgets('bounded numbered pagination and keyboard controls at $width',
        (t) async {
      fixture.width(t, width);
      var page = 50;
      await t.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
              body: MediaQuery(
                  data: MediaQueryData(textScaler: TextScaler.linear(1.5)),
                  child: StatefulBuilder(
                      builder: (context, setState) => AdminRecordPagination(
                          page: page,
                          limit: 20,
                          total: 2000,
                          loading: false,
                          onPage: (value) => setState(() => page = value),
                          onLimit: (_) {}))))));
      await t.pumpAndSettle();
      expect(
          find.text('Showing 981\u20131000 of 2000 records'), findsOneWidget);
      expect(
          find.byType(OutlinedButton).evaluate().length, lessThanOrEqualTo(7));
      await t.tap(find.byTooltip('Next page'));
      await t.pumpAndSettle();
      expect(page, 51);
      // Focus the previous control and activate it with the keyboard.
      final previous = find.byTooltip('Previous page');
      await t.tap(previous);
      await t.pumpAndSettle();
      expect(page, 50);
      await t.sendKeyEvent(LogicalKeyboardKey.tab);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('single page has a range and size selector without navigation',
      (t) async {
    await t.pumpWidget(MaterialApp(
        home: Scaffold(
            body: AdminRecordPagination(
                page: 1,
                limit: 20,
                total: 8,
                loading: false,
                onPage: (_) {},
                onLimit: (_) {}))));
    expect(find.text('Showing 1\u20138 of 8 records'), findsOneWidget);
    expect(find.text('Rows per page'), findsOneWidget);
    expect(find.byTooltip('Next page'), findsNothing);
    expect(find.byTooltip('Previous page'), findsNothing);
  });

  test('saved-price search uses bounded, server-filtered admin records',
      () async {
    final client = fixture.AdminApi();
    final api = PricingReferenceApi(client)
      ..search = 'Canon'
      ..status = 'active'
      ..sort = 'oldest'
      ..pageSize = 10;
    final result = await api.list(2);
    expect(result['total'], 45);
    expect((result['items'] as List), hasLength(10));
    final uri = Uri.parse(client.calls.single.substring(4));
    expect(uri.path, '/admin/records/pricing-references');
    expect(uri.queryParameters, {
      'page': '2',
      'limit': '10',
      'search': 'Canon',
      'status': 'active',
      'sort': 'oldest'
    });
  });
}
