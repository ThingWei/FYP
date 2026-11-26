import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_booking_chat.dart';
import 'package:renthub_flutter/features/live/live_chat_page.dart';
import 'package:renthub_flutter/features/live/live_owner_shell.dart';
import 'package:renthub_flutter/features/live/live_renter_shell.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';

class BookingChatApi extends ApiClient {
  BookingChatApi({this.owner = false, this.service = false})
      : super('https://example.invalid');
  final bool owner, service;
  int opens = 0, reads = 0, sends = 0;
  bool fail = false;
  Completer<dynamic>? gate;
  String get bookingId => 'RH-${service ? 'SVC' : 'BKG'}-2026-CHAT';
  Map<String, dynamic> get booking => {
        'publicId': bookingId,
        'listingId': 'l-test',
        'listingTitle': 'Booked listing',
        'listingType': service ? 'service' : 'physical',
        'ownerId': 'owner',
        'ownerName': 'Aina Owner',
        'renterId': 'renter',
        'renterName': 'Alex Renter',
        'startDate': '2026-11-20T01:00:00Z',
        'endDate': '2026-11-20T03:00:00Z',
        'status': 'completed',
        'paymentStatus': 'settled',
      };
  Map<String, dynamic> get conversation => {
        'publicId': 'THR-EXISTING',
        'bookingId': bookingId,
        'listingTitle': 'Booked listing',
        'otherParticipant': {
          'id': owner ? 'renter' : 'owner',
          'displayName': owner ? 'Alex Renter' : 'Aina Owner'
        },
      };
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/messages/threads/from-booking/$bookingId') {
      opens++;
      if (gate != null) return gate!.future;
      if (fail) throw ApiException(503, 'PRIVATE provider diagnostics');
      return conversation;
    }
    if (method == 'GET' && path == '/messages/threads/THR-EXISTING/messages') {
      reads++;
      return ApiItems([
        {
          'id': 'MSG-SAVED',
          'threadId': 'THR-EXISTING',
          'senderId': owner ? 'renter' : 'owner',
          'text': 'We can confirm the appointment here.'
        }
      ], {});
    }
    if (method == 'POST' && path.endsWith('/messages')) sends++;
    return <dynamic>[];
  }
}

User account(String id, {bool owner = false}) => User(
    id: id,
    name: id,
    email: '$id@example.test',
    roles: {owner ? UserRole.owner : UserRole.renter});

Widget host(LiveRentHubController controller, Widget child) =>
    ChangeNotifierProvider.value(
        value: controller,
        child: MaterialApp(
            theme: AppTheme.light,
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context)
                    .copyWith(textScaler: const TextScaler.linear(1.5)),
                child: child!),
            home: child));

Future<void> tapChat(WidgetTester tester, String label) async {
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
}

void main() {
  for (final owner in [false, true]) {
    for (final service in [false, true]) {
      for (final width in [360.0, 390.0]) {
        testWidgets(
            'booking details open saved chat: owner=$owner service=$service width=$width',
            (tester) async {
          await tester.binding.setSurfaceSize(Size(width, 1000));
          addTearDown(() => tester.binding.setSurfaceSize(null));
          final api = BookingChatApi(owner: owner, service: service);
          final controller = LiveRentHubController(api)
            ..profile = account(owner ? 'owner' : 'renter', owner: owner);
          addTearDown(controller.dispose);
          (owner ? controller.ownerWorkspace : controller.renterWorkspace)
              .bookings = [Booking.fromJson(api.booking)];
          await tester.pumpWidget(host(
              controller,
              owner
                  ? LiveOwnerRequestsPage(focusBookingId: api.bookingId)
                  : LiveRenterBookingsPage(focusBookingId: api.bookingId)));
          await tester.pumpAndSettle();
          final label = owner ? 'Chat with renter' : 'Chat with Owner';
          expect(find.text(label), findsOneWidget);
          await tapChat(tester, label);
          await tester.pumpAndSettle();
          expect(find.byType(LiveChatPage), findsOneWidget);
          expect(
              find.text(owner ? 'Alex Renter' : 'Aina Owner'), findsOneWidget);
          expect(find.text('We can confirm the appointment here.'),
              findsOneWidget);
          expect(api.opens, 1);
          expect(api.reads, 1);
          expect(api.sends, 0);
          await tester.pageBack();
          await tester.pumpAndSettle();
          expect(find.text(label), findsOneWidget);
          expect(
              tester
                  .widget<TextButton>(find.widgetWithText(TextButton, label))
                  .onPressed,
              isNotNull);
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets(
      'opening chat prevents repeated taps and ignores an account change',
      (tester) async {
    final api = BookingChatApi()..gate = Completer<dynamic>();
    final controller = LiveRentHubController(api)..profile = account('renter');
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(
        controller,
        Scaffold(
            body: BookingChatButton(booking: Booking.fromJson(api.booking)))));
    await tester.tap(find.text('Chat with Owner'));
    await tester.pump();
    expect(find.text('Opening chat…'), findsOneWidget);
    await tester.tap(find.text('Opening chat…'));
    expect(api.opens, 1);
    controller.profile = account('different-renter');
    api.gate!.complete(api.conversation);
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsNothing);
    expect(api.reads, 0);
    expect(find.text('Chat with Owner'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'chat errors preserve details and allow retry without leaking diagnostics',
      (tester) async {
    final api = BookingChatApi()..fail = true;
    final controller = LiveRentHubController(api)..profile = account('renter');
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(
        controller,
        Scaffold(
            body: BookingChatButton(booking: Booking.fromJson(api.booking)))));
    await tester.tap(find.text('Chat with Owner'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open chat.'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(find.byType(LiveChatPage), findsNothing);
    api.fail = false;
    await tester.tap(find.text('Chat with Owner'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsOneWidget);
    expect(api.opens, 2);
  });

  testWidgets('chat is unavailable to a non-participant in either role',
      (tester) async {
    final api = BookingChatApi();
    final controller = LiveRentHubController(api)
      ..profile = account('stranger');
    addTearDown(controller.dispose);
    await tester.pumpWidget(host(
        controller,
        Scaffold(
            body: Column(children: [
          BookingChatButton(booking: Booking.fromJson(api.booking)),
          BookingChatButton(
              booking: Booking.fromJson(api.booking), owner: true),
        ]))));
    expect(find.byType(TextButton), findsNothing);
    expect(api.opens, 0);
  });
}
