import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/utils/rental_stage.dart';
import 'package:renthub_flutter/features/live/admin_record_models.dart';
import 'package:renthub_flutter/features/live/admin_record_widgets.dart';
import 'package:renthub_flutter/features/live/notification_preview.dart';
import 'package:renthub_flutter/features/live/live_listing_photo_viewer.dart';
import 'admin_usability_test.dart' as fixtures;

void main() {
  test(
      'linked rental stages replace approval labels without treating review as expiry',
      () {
    Map<String, dynamic> booking(String status, {Map? handover}) => {
          'status': 'approved',
          'paymentStatus': 'authorized',
          'listingType': 'physical',
          'rentalSummary': {
            'status': status,
            'listingType': 'physical',
            'endDate': '2026-11-22T00:00:00Z',
            if (handover != null) 'handover': handover
          },
        };
    final clock = DateTime.utc(2026, 11, 23);
    expect(adminRentalStage(booking('scheduled'), booking: true, now: clock),
        'Scheduled');
    expect(
        adminRentalStage(
            booking('scheduled',
                handover: {'version': 2, 'receiptStatus': 'pending'}),
            booking: true,
            now: clock),
        'Handover needs review');
    for (final status in [
      'completed',
      'disputed',
      'return_submitted',
      'overdue',
      'active',
      'expired'
    ]) {
      expect(adminRentalStage(booking(status), booking: true, now: clock),
          rentalStageLabel(rentalStatus: status));
    }
    expect(
        adminRecordStatus(
            'bookings', {'status': 'pending', 'paymentStatus': 'unpaid'}),
        'Awaiting payment');
    expect(
        adminRecordStatus(
            'bookings', {'status': 'pending', 'paymentStatus': 'authorized'}),
        'Awaiting Owner approval');
    expect(
        adminRecordStatus('bookings', {
          'status': 'pending',
          'paymentStatus': 'unpaid',
          'paymentDueAt': '2020-01-01T00:00:00Z'
        }),
        'Expired');
  });

  test(
      'receipt boundaries use the inclusive Malaysian end date and service isolation',
      () {
    String stage(DateTime now,
            {String receipt = 'pending', bool service = false}) =>
        rentalStageLabel(
            bookingStatus: 'approved',
            rentalStatus: 'scheduled',
            handoverVersion: 2,
            receiptStatus: receipt,
            end: DateTime(2026, 11, 22),
            now: now,
            service: service);
    expect(stage(DateTime.utc(2026, 11, 22, 15, 59, 59)),
        'Awaiting renter confirmation');
    expect(stage(DateTime.utc(2026, 11, 22, 16)), 'Handover needs review');
    expect(stage(DateTime.utc(2026, 11, 22), receipt: 'processing'),
        'Confirming item receipt');
    expect(stage(DateTime.utc(2026, 11, 23), receipt: 'acknowledged'),
        'Scheduled');
    expect(stage(DateTime.utc(2026, 11, 23), service: true), 'Scheduled');
  });

  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets(
        'compact notification at $width expands independently with large text',
        (tester) async {
      tester.view.physicalSize = Size(width, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var opens = 0;
      await tester.pumpWidget(MaterialApp(
          home: MediaQuery(
              data: MediaQueryData(
                  size: Size(width, 1600),
                  textScaler: const TextScaler.linear(1.5)),
              child: Scaffold(
                  body: ListView(children: [
                ListTile(
                    onTap: () => opens++,
                    title: NotificationPreview(
                        title: List.filled(15, 'Booking update').join(' '),
                        body: List.filled(35, 'Please check your return.')
                            .join(' ')))
              ])))));
      final texts = tester.widgetList<Text>(find.byType(Text)).toList();
      expect(texts[0].maxLines, 1);
      expect(texts[1].maxLines, 2);
      expect(texts[1].overflow, TextOverflow.ellipsis);
      await tester.tap(find.text('See more'));
      await tester.pump();
      expect(opens, 0);
      expect(tester.widgetList<Text>(find.byType(Text)).first.maxLines, isNull);
      await tester.ensureVisible(find.text('See less'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('See less'));
      await tester.pump();
      expect(opens, 0);
      await tester.ensureVisible(find.textContaining('Booking update').first);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Booking update').first);
      expect(opens, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('short notifications do not offer expansion', (tester) async {
    await tester.pumpWidget(const MaterialApp(
        home: Scaffold(
            body: NotificationPreview(title: 'Update', body: 'Ready.'))));
    expect(find.text('See more'), findsNothing);
  });

  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets('admin handover and return galleries stay separate at $width',
        (tester) async {
      fixtures.width(tester, width);
      final controller = fixtures.DocumentPreviewController();
      addTearDown(controller.dispose);
      final boundary = GlobalKey();
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        await tester.runAsync(() async {
          await (FontLoader('Inter')
                ..addFont(
                    rootBundle.load('assets/fonts/inter/InterVariable.ttf')))
              .load();
          await (FontLoader('MaterialIcons')
                ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf')))
              .load();
        });
      }
      await tester.pumpWidget(fixtures.host(
          RepaintBoundary(
              key: boundary,
              child: SingleChildScrollView(
                  child: AdminRentalEvidence(rental: {
                'status': 'completed',
                'listingType': 'physical',
                'handover': {
                  'condition': 'Good',
                  'notes': 'Small mark on the base.',
                  'recordedAt': '2026-11-21T02:00:00Z',
                  'version': 2,
                  'receiptStatus': 'acknowledged',
                  'acknowledgedAt': '2026-11-21T03:00:00Z',
                  'evidence': ['upload://handover-1', 'upload://handover-2']
                },
                'returnSubmission': {
                  'condition': 'Good',
                  'notes': 'Returned with accessories.',
                  'recordedAt': '2026-11-22T02:00:00Z',
                  'evidence': ['upload://return-1']
                },
                'returnOutcome': {
                  'condition': 'Good',
                  'depositDeduction': 0,
                  'confirmedAt': '2026-11-22T03:00:00Z'
                },
              }))),
          controller,
          scale: 1.5));
      await tester.pumpAndSettle();
      expect(find.text('Renter confirmed receipt'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (const bool.fromEnvironment('CAPTURE_UI')) {
        await tester.runAsync(() async {
          final image = await (boundary.currentContext!.findRenderObject()
                  as RenderRepaintBoundary)
              .toImage();
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final file = File(
              'build/ui-checks/admin-rental-evidence-${width.toInt()}.png');
          await file.parent.create(recursive: true);
          await file.writeAsBytes(bytes!.buffer.asUint8List());
        });
      }
      for (final label in ['Handover photo 2', 'Return photo 1']) {
        final photo = find.bySemanticsLabel('Preview $label');
        await tester.ensureVisible(photo);
        await tester.pumpAndSettle();
        await tester.tap(photo);
        await tester.pumpAndSettle();
        final viewer =
            tester.widget<ListingPhotoViewer>(find.byType(ListingPhotoViewer));
        expect(
            viewer.photos,
            label.startsWith('Handover')
                ? ['upload://handover-1', 'upload://handover-2']
                : ['upload://return-1']);
        expect(viewer.initialIndex, label.startsWith('Handover') ? 1 : 0);
        expect(
            tester.widget<Scaffold>(find.byType(Scaffold).last).backgroundColor,
            Colors.black);
        await tester.tap(find.byTooltip('Close photos'));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
      'admin evidence separates handover from return and does not invent legacy receipt',
      (tester) async {
    await tester.pumpWidget(MaterialApp(
        home: Scaffold(
            body: SingleChildScrollView(
                child: AdminRentalEvidence(rental: {
      'status': 'completed',
      'listingType': 'physical',
      'handover': {
        'condition': 'Good',
        'notes': 'Owner handover notes',
        'recordedAt': '2026-11-21T02:00:00Z'
      },
      'returnSubmission': {
        'condition': 'Good',
        'notes': 'Renter return notes',
        'recordedAt': '2026-11-22T02:00:00Z'
      },
      'returnOutcome': {
        'condition': 'Good',
        'depositDeduction': 0,
        'confirmedAt': '2026-11-22T03:00:00Z'
      },
    })))));
    expect(find.text('Handover photos & condition'), findsOneWidget);
    expect(find.text('Return photos & condition'), findsOneWidget);
    expect(find.text('Owner handover notes'), findsOneWidget);
    expect(find.text('Renter return notes'), findsOneWidget);
    expect(find.text('Renter confirmation was not recorded'), findsOneWidget);
    expect(find.text('No photos were recorded.'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'service and missing rental records have honest non-physical details',
      (tester) async {
    for (final record in <Map?>[
      null,
      {
        'listingType': 'service',
        'status': 'completion_pending',
        'serviceDeliveredAt': '2026-11-22T03:00:00Z'
      }
    ]) {
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: AdminRentalEvidence(rental: record))));
      expect(find.text('Handover photos & condition'), findsNothing);
      expect(find.text('Return photos & condition'), findsNothing);
      expect(
          find.text(record == null
              ? 'No rental record is available for this booking.'
              : 'Service progress'),
          findsOneWidget);
    }
  });
}
