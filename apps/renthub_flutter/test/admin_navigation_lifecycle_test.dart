import 'dart:async';
import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/features/live/admin_booking_chart.dart';
import 'package:renthub_flutter/features/live/admin_record_widgets.dart';
import 'package:renthub_flutter/features/live/live_admin_app.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'admin_usability_test.dart' as fixture;
import 'admin_dashboard_verification_test.dart' as chart;

class _NavigationController extends LiveRentHubController {
  _NavigationController(super.api);
  @override
  Future<void> connectAdminMessaging() async {}
}

Future<void> navigate(WidgetTester t, String label, double width) async {
  if (width < 1024) {
    await t.tap(find.byTooltip('Open navigation menu'));
    await t.pumpAndSettle();
  }
  final destination = find.widgetWithText(ListTile, label);
  await t.ensureVisible(destination);
  // A different page may still have an intentionally unresolved request.
  // Navigation must remain usable while its progress indicator animates.
  await t.pump();
  await t.tap(destination);
  await t.pumpAndSettle();
  expect(t.takeException(), isNull, reason: 'Navigating to $label');
}

void main() {
  for (final width in [390.0, 1440.0]) {
    testWidgets(
        'admin destinations survive repeated navigation and reassembly at $width',
        (t) async {
      fixture.width(t, width);
      final c = _NavigationController(fixture.AdminApi())
        ..profile = User.fromJson(fixture.adminUser);
      addTearDown(c.dispose);
      await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
      await t.pumpAndSettle();
      for (final label in [
        'Users',
        'Listings',
        'Users',
        'Verification',
        'Bookings & Transactions',
        'Disputes & Claims',
        'Reports',
        'Reviews',
        'Platform Settings',
        'Audit Logs',
        'Dashboard',
        'Users',
        'Listings',
        'Users'
      ]) {
        await navigate(t, label, width);
        t.binding.buildOwner!.reassemble(t.binding.rootElement!);
        await t.pumpAndSettle();
        expect(t.takeException(), isNull, reason: 'Reassembly on $label');
      }
    });
  }

  testWidgets('open hover tooltip can be removed with Users navigation',
      (t) async {
    fixture.width(t, 1440);
    final c = _NavigationController(fixture.AdminApi())
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
    await t.pumpAndSettle();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(0, 0));
    addTearDown(mouse.removePointer);
    await mouse.moveTo(t.getCenter(find.byTooltip('Refresh overview')));
    await t.pump(const Duration(seconds: 1));
    t.binding.buildOwner!.reassemble(t.binding.rootElement!);
    await t.pumpAndSettle();
    await navigate(t, 'Users', 1440);
    await mouse.moveTo(t.getCenter(find.byTooltip('Refresh records')));
    await t.pump(const Duration(seconds: 1));
    await navigate(t, 'Listings', 1440);
    await navigate(t, 'Users', 1440);
    expect(find.byType(AdminRecordsTable), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('native mouse navigation removes an animating tooltip safely',
      (t) async {
    fixture.width(t, 1440);
    final c = _NavigationController(fixture.AdminApi())
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
    await t.pumpAndSettle();
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: const Offset(0, 0));
    addTearDown(mouse.removePointer);
    for (final label in ['Users', 'Listings', 'Users', 'Dashboard', 'Users']) {
      final refresh = find.byTooltip(label == 'Users' &&
              find.byTooltip('Refresh records').evaluate().isEmpty
          ? 'Refresh overview'
          : 'Refresh records');
      if (refresh.evaluate().isNotEmpty) {
        await mouse.moveTo(t.getCenter(refresh));
        await t.pump(const Duration(seconds: 1));
      }
      final target = t.getCenter(find.widgetWithText(ListTile, label));
      await mouse.moveTo(target);
      await mouse.down(target);
      await mouse.up();
      // Rebuild while the tooltip's exit animation can still be running.
      await t.pump(const Duration(milliseconds: 16));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull, reason: 'Mouse navigation to $label');
    }
  });

  testWidgets(
      'late Users response cannot affect another destination or account',
      (t) async {
    fixture.width(t, 1440);
    final api = fixture.AdminApi();
    final c = _NavigationController(api)
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
    await t.pumpAndSettle();
    final pending = Completer<Map<String, dynamic>>();
    api.pending = pending;
    await t.tap(find.widgetWithText(ListTile, 'Users'));
    await t.pump();
    await navigate(t, 'Listings', 1440);
    c.profile = User.fromJson({...fixture.adminUser, 'authId': 'other-admin'});
    c.notifyListeners();
    await t.pumpAndSettle();
    pending.complete({
      'data': [
        {...fixture.record('users'), 'displayName': 'Old account response'}
      ],
      'meta': {'page': 1, 'limit': 20, 'total': 1}
    });
    await t.pumpAndSettle();
    expect(find.text('Old account response'), findsNothing);
    await navigate(t, 'Users', 1440);
    expect(find.byTooltip('Refresh records'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('Users details and filters survive resizing and repeated closing',
      (t) async {
    fixture.width(t, 1440);
    final c = _NavigationController(fixture.AdminApi())
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
    await t.pumpAndSettle();
    await navigate(t, 'Users', 1440);
    await t.tap(find.text('All statuses'));
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(390, 1000);
    await t.pumpAndSettle();
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pumpAndSettle();
    for (var index = 0; index < 3; index++) {
      await t.ensureVisible(find.text('View details').first);
      await t.pumpAndSettle();
      await t.tap(find.text('View details').first);
      await t.pumpAndSettle();
      t.view.physicalSize = Size(index.isEven ? 1440 : 390, 1000);
      await t.pumpAndSettle();
      await t.tap(find.byTooltip('Close details'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
    }
  });

  testWidgets(
      'pie, hover help and Users transition keep independent widget trees',
      (t) async {
    fixture.width(t, 1440);
    final c = _NavigationController(chart.ChartApi())
      ..profile = User.fromJson(fixture.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(const LiveAdminShell(), c));
    await t.pumpAndSettle();
    await t.ensureVisible(find.byType(AdminBookingChart));
    await t.pumpAndSettle();
    await t.tap(find.text('Pie chart'));
    await t.pumpAndSettle();
    t.binding.buildOwner!.reassemble(t.binding.rootElement!);
    await t.pumpAndSettle();
    await navigate(t, 'Users', 1440);
    await navigate(t, 'Dashboard', 1440);
    expect(find.byType(AdminBookingChart), findsOneWidget);
    expect(t.takeException(), isNull);
  });
}
