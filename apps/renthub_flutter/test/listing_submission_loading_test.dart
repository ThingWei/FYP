import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/features/live/live_owner_shell.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'package:renthub_flutter/shared/widgets/account_components.dart';
import 'package:renthub_flutter/shared/widgets/blocking_progress.dart';
import 'listing_draft_test.dart' as fixtures;

User verifiedOwner() => User.fromJson({
      'authId': 'owner',
      'displayName': 'Test Owner',
      'roles': ['renter', 'owner'],
      'verification': {'status': 'approved', 'documentType': 'mykad'},
    });
Listing item(bool service, {String status = 'draft'}) => Listing.fromJson({
      'publicId': 'l-test',
      'ownerId': 'owner',
      'title': 'Camera rental package',
      'description':
          'A complete package for a local event or photography project.',
      'category': service ? 'Services' : 'Devices',
      'subcategory': 'Cameras',
      'listingType': service ? 'service' : 'physical',
      'status': status,
      'dailyPrice': 85,
      'location': 'Kuala Lumpur',
      'state': 'Kuala Lumpur',
      'brand': 'Sony',
      'productModel': 'Alpha A7',
      'itemAgeYears': 1,
      'condition': 'Excellent',
      'fulfilmentMethods': ['pickup'],
      'images': ['upload://UPL-ONE', 'upload://UPL-TWO', 'upload://UPL-THREE'],
      if (service)
        'serviceDetails': {'durationMinutes': 60, 'venueMode': 'online'},
    });

class SubmissionApi extends fixtures.DraftApi {
  @override
  Future<Uint8List> downloadBytes(String path) async => base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=');
}

class SubmissionController extends LiveRentHubController {
  SubmissionController(this.service) : super(SubmissionApi()) {
    profile = verifiedOwner();
  }
  final bool service;
  Completer<User>? identityGate;
  var saveGate = Completer<Listing>();
  var submitGate = Completer<Listing>();
  int checks = 0, creates = 0, updates = 0, submits = 0;
  @override
  Future<User> refreshIdentityProfile() async {
    checks++;
    return identityGate == null ? profile! : await identityGate!.future;
  }

  @override
  Future<Listing> createOwnerListing(Map<String, dynamic> payload,
      {bool submitForReview = true}) {
    creates++;
    return saveGate.future;
  }

  @override
  Future<Listing> updateOwnerListing(String id, Map<String, dynamic> payload,
      {bool submitForReview = true}) {
    updates++;
    return saveGate.future;
  }

  @override
  Future<Listing> submitOwnerListing(String id) {
    submits++;
    return submitGate.future;
  }
}

Future<void> openForm(WidgetTester tester, SubmissionController c,
    {bool existing = true, double width = 390}) async {
  await tester.binding.setSurfaceSize(Size(width, 900));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  addTearDown(c.dispose);
  await tester.pumpWidget(fixtures.app(c,
      service: c.service, listing: existing ? item(c.service) : null));
  await fixtures.press(tester, 'Open form');
}

Future<VoidCallback> beginSubmit(WidgetTester tester) async {
  final finder = find.byType(RentHubActionButton);
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  final callback = tester.widget<RentHubActionButton>(finder).onPressed!;
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 100));
  return callback;
}

void expectBlocking(WidgetTester tester, String label) {
  expect(find.text(label), findsOneWidget);
  expect(tester.widget<BlockingProgress>(find.byType(BlockingProgress)).busy,
      isTrue);
  expect(tester.widget<PopScope>(find.byType(PopScope).last).canPop, isFalse);
  expect(
      find.descendant(
          of: find.byType(BlockingProgress),
          matching: find.byWidgetPredicate(
              (widget) => widget is ModalBarrier && !widget.dismissible)),
      findsOneWidget);
}

void main() {
  for (final service in [false, true]) {
    for (final width in [360.0, 390.0]) {
      testWidgets(
          'submission stays visible and blocks repeat/back actions: service=$service width=$width',
          (tester) async {
        final c = SubmissionController(service)
          ..identityGate = Completer<User>();
        await openForm(tester, c, width: width);
        final retry = await beginSubmit(tester);
        expectBlocking(tester, 'Checking verification…');
        retry();
        expect(c.checks, 1);
        c.identityGate!.complete(verifiedOwner());
        await tester.pump(const Duration(milliseconds: 100));
        expectBlocking(tester, 'Saving listing…');
        await tester.tapAt(tester.getCenter(find.byType(RentHubActionButton)));
        retry();
        expect(c.updates, 1);
        expect(c.submits, 0);
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(LiveListingForm), findsOneWidget);
        c.saveGate.complete(item(service));
        await tester.pump(const Duration(milliseconds: 100));
        expectBlocking(tester, 'Submitting for review…');
        expect(c.submits, 1);
        c.submitGate.complete(item(service, status: 'pending_review'));
        await tester.pumpAndSettle();
        expect(find.byType(LiveListingForm), findsNothing);
        expect(find.text('Changes submitted for moderation'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final service in [false, true]) {
    testWidgets(
        'new draft has blocking progress without verification: service=$service',
        (tester) async {
      final c = SubmissionController(service);
      await openForm(tester, c, existing: false);
      await tester.ensureVisible(find.text('Save Draft'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save Draft'));
      await tester.pump(const Duration(milliseconds: 100));
      expectBlocking(tester, 'Saving draft…');
      expect(c.creates, 1);
      expect(c.checks, 0);
      c.saveGate.complete(item(service));
      await tester.pumpAndSettle();
      expect(find.byType(LiveListingForm), findsNothing);
      expect(c.submits, 0);
    });
  }

  testWidgets('failed review submission unlocks the retained form for retry',
      (tester) async {
    final c = SubmissionController(true);
    await openForm(tester, c);
    await beginSubmit(tester);
    c.saveGate.complete(item(true));
    await tester.pump(const Duration(milliseconds: 100));
    expectBlocking(tester, 'Submitting for review…');
    c.submitGate.completeError(ApiException(503, 'PRIVATE diagnostics'));
    await tester.pumpAndSettle();
    expect(tester.widget<BlockingProgress>(find.byType(BlockingProgress)).busy,
        isFalse);
    expect(tester.widget<PopScope>(find.byType(PopScope).last).canPop, isTrue);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(
        tester.widget<TextFormField>(fixtures.field('Title')).controller!.text,
        'Camera rental package');
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    c.saveGate = Completer<Listing>();
    c.submitGate = Completer<Listing>();
    await beginSubmit(tester);
    expectBlocking(tester, 'Saving listing…');
    c.saveGate.complete(item(true));
    await tester.pump(const Duration(milliseconds: 100));
    c.submitGate.complete(item(true, status: 'pending_review'));
    await tester.pumpAndSettle();
    expect(c.updates, 2);
    expect(c.submits, 2);
    expect(c.creates, 0);
    expect(find.byType(LiveListingForm), findsNothing);
  });

  testWidgets('invalid form shows validation without locking or sending',
      (tester) async {
    final c = SubmissionController(true);
    await openForm(tester, c, existing: false);
    await beginSubmit(tester);
    await tester.pumpAndSettle();
    expect(tester.widget<BlockingProgress>(find.byType(BlockingProgress)).busy,
        isFalse);
    expect(c.checks, 0);
    expect(c.creates, 0);
    expect(c.submits, 0);
    expect(find.byType(LiveListingForm), findsOneWidget);
  });

  testWidgets(
      'verification prompt remains usable and declining unlocks the form',
      (tester) async {
    final c = SubmissionController(true)
      ..profile = User.fromJson({
        'authId': 'owner',
        'displayName': 'Test Owner',
        'roles': ['renter', 'owner'],
        'verification': {'status': 'unverified'},
      });
    await openForm(tester, c);
    await beginSubmit(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Identity verification required'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await tester.pumpAndSettle();
    expect(tester.widget<BlockingProgress>(find.byType(BlockingProgress)).busy,
        isFalse);
    expect(c.updates, 0);
    expect(c.creates, 0);
    expect(c.submits, 0);
    expect(find.byType(LiveListingForm), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
