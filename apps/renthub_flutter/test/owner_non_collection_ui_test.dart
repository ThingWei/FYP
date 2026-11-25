import 'dart:convert';
import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/core/utils/calendar_date.dart';
import 'package:renthub_flutter/features/live/live_handover_receipt.dart';
import 'package:renthub_flutter/features/live/notification_preview.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'handover_receipt_test.dart' as fixture;

class ExpiryApi extends fixture.ReceiptApi {
  ExpiryApi() {
    rental['startDate'] = calendarDateApiValue(
        malaysiaCalendarToday().subtract(const Duration(days: 1)));
    rental['endDate'] = calendarDateApiValue(
        malaysiaCalendarToday().add(const Duration(days: 2)));
  }
  bool failExpiry = false, uncertainExpiry = false, failReadAfterExpiry = false;
  bool changedOnRead = false;
  Completer<void>? focusedRead;
  @override
  Map<String, dynamic> get booking => {
        ...super.booking,
        'status': rental['status'] == 'expired' ? 'expired' : 'approved',
        'paymentStatus': rental['status'] == 'expired' ? 'voided' : 'authorized'
      };
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (method == 'POST' && path.endsWith('/handover/not-completed')) {
      posts.add(path);
      expect((body as Map)['confirmedNotHandedOver'], true);
      expect(body['handoverId'], rental['handover']['handoverId']);
      if (failExpiry) throw ApiException(0, 'Connection interrupted');
      rental['status'] = 'expired';
      rental['expiryReason'] = 'not_collected';
      rental['nonCollectionConfirmation'] = {
        'confirmedBy': 'owner',
        'confirmedAt': '2026-11-25T10:00:00Z',
        'handoverId': rental['handover']['handoverId']
      };
      if (uncertainExpiry) throw ApiException(0, 'Response interrupted');
      return jsonDecode(jsonEncode(rental));
    }
    if (path.startsWith('/bookings/owner')) return [booking];
    if (path.startsWith('/rentals/owner')) {
      return [jsonDecode(jsonEncode(rental))];
    }
    if (path == '/rentals/${rental['publicId']}') {
      if (focusedRead != null) await focusedRead!.future;
      if (changedOnRead) {
        rental['handover']['handoverId'] =
            '00000000-0000-4000-8000-000000000002';
      }
      if (failReadAfterExpiry && rental['status'] == 'expired') {
        throw ApiException(0, 'Read interrupted');
      }
    }
    return super.request(method, path, body: body);
  }
}

void main() {
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets(
        'Owner confirms non-collection after pickup and keeps evidence at $width',
        (tester) async {
      final api = ExpiryApi();
      final c = fixture.ReceiptController(api, owner: true);
      addTearDown(c.dispose);
      await fixture.showReceipt(tester, c, owner: true, width: width);
      await fixture.press(tester, 'Item not handed over');
      expect(api.posts, isEmpty);
      expect(find.text('Item was not handed over?'), findsOneWidget);
      await fixture.press(tester, 'Expire booking');
      expect(api.posts.length, 1);
      expect(c.ownerRentals.single.status, 'expired');
      expect(find.text('Item not handed over'), findsNothing);
      expect(find.text('Review handover'), findsNothing);
      expect(find.text('Handover needs review'), findsNothing);
      expect(find.text('Expired'), findsWidgets);
      expect(find.textContaining('Owner confirmed item not handed over'),
          findsOneWidget);
      expect(find.byType(HandoverPhotosSection), findsOneWidget);
      expect(c.ownerRentals.single.handover!.photos, hasLength(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'cancelling confirmation does not change booking or send a request',
      (tester) async {
    final api = ExpiryApi();
    final current = fixture.ReceiptController(api, owner: true);
    addTearDown(current.dispose);
    await fixture.showReceipt(tester, current, owner: true);
    await fixture.press(tester, 'Item not handed over');
    await fixture.press(tester, 'Cancel');
    expect(api.posts, isEmpty);
    expect(current.ownerRentals.single.status, 'scheduled');
  });

  testWidgets('stale handover is refreshed and blocked without submitting',
      (tester) async {
    final api = ExpiryApi()..changedOnRead = true;
    final c = fixture.ReceiptController(api, owner: true);
    addTearDown(c.dispose);
    await fixture.showReceipt(tester, c, owner: true);
    await fixture.press(tester, 'Item not handed over');
    expect(api.posts, isEmpty);
    expect(find.text('Item was not handed over?'), findsNothing);
    expect(find.textContaining('This booking changed.'), findsOneWidget);
  });

  testWidgets('uncertain successful expiry is reconciled without resending',
      (tester) async {
    final api = ExpiryApi()..uncertainExpiry = true;
    final c = fixture.ReceiptController(api, owner: true);
    addTearDown(c.dispose);
    await fixture.showReceipt(tester, c, owner: true);
    await fixture.press(tester, 'Item not handed over');
    await fixture.press(tester, 'Expire booking');
    expect(api.posts.length, 1);
    expect(c.ownerRentals.single.status, 'expired');
    expect(find.text('Item not handed over'), findsNothing);
    expect(find.text('Check latest status'), findsNothing);
  });

  testWidgets(
      'failed expiry requires a status check before another confirmation',
      (tester) async {
    final api = ExpiryApi()..failExpiry = true;
    final c = fixture.ReceiptController(api, owner: true);
    addTearDown(c.dispose);
    await fixture.showReceipt(tester, c, owner: true);
    await fixture.press(tester, 'Item not handed over');
    await fixture.press(tester, 'Expire booking');
    expect(api.posts.length, 1);
    await fixture.press(tester, 'Check latest status');
    expect(api.posts.length, 1);
    expect(find.text('Item not handed over'), findsOneWidget);
    expect(c.ownerRentals.single.status, 'scheduled');
  });

  testWidgets('account change during refresh prevents the Owner confirmation',
      (tester) async {
    final api = ExpiryApi()..focusedRead = Completer<void>();
    final c = fixture.ReceiptController(api, owner: true);
    addTearDown(c.dispose);
    await fixture.showReceipt(tester, c, owner: true);
    await tester.ensureVisible(find.text('Item not handed over'));
    await tester.tap(find.text('Item not handed over'));
    await tester.pump();
    c.profile = fixture.receiptRenter;
    c.notifyListeners();
    api.focusedRead!.complete();
    await tester.pumpAndSettle();
    expect(api.posts, isEmpty);
    expect(find.text('Item was not handed over?'), findsNothing);
  });

  test(
      'non-collection action is unavailable before pickup ends, to services and terminal receipts',
      () {
    final api = ExpiryApi();
    expect(Rental.fromJson(api.rental).canConfirmNotCollected, true);
    for (final change in [
      {'startDate': calendarDateApiValue(malaysiaCalendarToday())},
      {'status': 'active'},
      {'status': 'expired'},
      {'listingType': 'service'},
      {
        'handover': {...api.rental['handover'], 'receiptStatus': 'processing'}
      },
      {
        'handover': {...api.rental['handover'], 'receiptStatus': 'acknowledged'}
      },
    ]) {
      expect(Rental.fromJson({...api.rental, ...change}).canConfirmNotCollected,
          false);
    }
    expect(
        Rental.fromJson({
          ...api.rental,
          'nonCollectionConfirmation': {'confirmedAt': '2026-11-25T10:00:00Z'}
        }).withStatus('expired').nonCollectionConfirmedAt,
        DateTime.utc(2026, 11, 25, 10));
  });

  for (final scale in [1.0, 1.5, 2.0]) {
    testWidgets(
        'See more is an inline control after the ellipsis at scale $scale',
        (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final boundary = GlobalKey();
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        await tester.runAsync(() async {
          await (FontLoader('Inter')
                ..addFont(
                    rootBundle.load('assets/fonts/inter/InterVariable.ttf')))
              .load();
        });
      }
      var navigations = 0;
      await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: MediaQuery(
              data: MediaQueryData(
                  size: const Size(390, 1200),
                  textScaler: TextScaler.linear(scale)),
              child: Scaffold(
                  body: RepaintBoundary(
                      key: boundary,
                      child: Material(
                          color: AppColors.surface,
                          child: SingleChildScrollView(
                              child: ListTile(
                                  onTap: () => navigations++,
                                  title: NotificationPreview(
                                      title: 'Booking update',
                                      body: List.filled(16,
                                              'Item received 👨‍👩‍👧‍👦. Please review your booking.')
                                          .join(' '))))))))));
      final button = find.widgetWithText(TextButton, 'See more');
      final paragraph = find.byWidgetPredicate((widget) =>
          widget is RichText && widget.text.toPlainText().contains('\uFFFC'));
      final rect = tester.getRect(paragraph), control = tester.getRect(button);
      expect(control.left.isFinite && control.top.isFinite, true);
      expect(control.bottom, lessThanOrEqualTo(rect.bottom + 1));
      expect(control.right, lessThanOrEqualTo(rect.right + 1));
      expect(control.height, greaterThanOrEqualTo(48));
      final text = tester.widget<RichText>(paragraph).text as TextSpan;
      expect(text.toPlainText(includePlaceholders: false), endsWith('\u2026 '));
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = File('build/ui-checks/inline-notification-$scale.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      await tester.tap(button);
      await tester.pump();
      expect(navigations, 0);
      expect(find.text('See less'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('inline expansion supports keyboard activation', (tester) async {
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: SingleChildScrollView(
                child: SizedBox(
                    width: 340,
                    child: NotificationPreview(
                        title: 'Booking update',
                        body: List.filled(20, 'Please review the booking.')
                            .join(' ')))))));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(find.text('See less'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
