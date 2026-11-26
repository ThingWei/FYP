import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_notification_navigation.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/features/live/live_shared_pages.dart';
import 'package:renthub_flutter/modules/user/controllers/auth_controller.dart';
import 'package:renthub_flutter/modules/user/repositories/auth_repository.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'listing_detail_date_design_test.dart' as detail;

class EnquiryApi extends detail.DetailApi {
  EnquiryApi({this.service = false, this.owner = false});
  final bool service, owner;
  int opens = 0, sends = 0;
  bool fail = false;
  Completer<dynamic>? gate;
  String get title => service ? 'Photography session' : 'Demo camera';
  Map<String, dynamic> get conversation => {
        'publicId': 'THR-ENQUIRY',
        'kind': 'listing_enquiry',
        'listingTitle': title,
        'listingId': 'l-camera',
        'bookingCount': 0,
        'otherParticipant': {
          'id': owner ? 'renter' : 'owner',
          'displayName': owner ? 'Alex Renter' : 'Demo Owner'
        },
      };
  Map<String, dynamic> message(String text) => {
        'publicId': 'MSG-ENQUIRY',
        'threadId': 'THR-ENQUIRY',
        'senderId': 'renter',
        'recipientId': 'owner',
        'text': text,
        'listingContext': {
          'listingId': 'l-camera',
          'title': title,
          'listingType': service ? 'service' : 'physical'
        },
      };
  @override
  Future<dynamic> request(String method, String path, {Object? body}) async {
    if (path == '/messages/threads/from-listing/l-camera') {
      calls.add((method, path));
      opens++;
      if (gate != null) return gate!.future;
      if (fail) throw ApiException(503, 'PRIVATE diagnostics');
      return conversation;
    }
    if (path == '/messages/threads/THR-ENQUIRY/messages') {
      if (method == 'POST') {
        sends++;
        return message((body as Map)['text'] as String);
      }
      return ApiItems([message('Is this available for my event?')], {});
    }
    if (path == '/messages/threads/THR-ENQUIRY') return conversation;
    if (path == '/messages/threads' || path.startsWith('/messages/threads?')) {
      return ApiItems([conversation], {'page': 1, 'limit': 20, 'total': 1});
    }
    if (path.endsWith('/target')) {
      return {'kind': 'chat', 'threadId': 'THR-ENQUIRY'};
    }
    if (path.endsWith('/read')) return {};
    return super.request(method, path, body: body);
  }
}

Widget host(LiveRentHubController controller, Widget child) =>
    ChangeNotifierProvider.value(
        value: controller,
        child: MaterialApp(theme: AppTheme.light, home: child));
User viewer(String id) => User(
    id: id,
    name: id,
    email: '$id@example.test',
    roles: {UserRole.renter, UserRole.owner});

void main() {
  for (final service in [false, true]) {
    for (final width in [360.0, 390.0]) {
      testWidgets(
          'listing opens enquiry before booking: service=$service width=$width',
          (tester) async {
        final api = EnquiryApi(service: service);
        final c = await detail.mountDetail(tester, api,
            service: service, width: width, scale: 1.5);
        expect(tester.takeException(), isNull, reason: 'Listing layout');
        expect(find.text('Chat with Owner'), findsOneWidget);
        await tester.ensureVisible(find.text('Chat with Owner'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Chat with Owner'));
        await tester.pumpAndSettle();
        expect(find.byType(LiveChatPage), findsOneWidget);
        expect(tester.takeException(), isNull, reason: 'Chat layout');
        expect(find.text('Enquiry about ${api.title}'), findsOneWidget);
        expect(find.text('About: ${api.title}'), findsOneWidget);
        expect(api.opens, 1);
        expect(api.sends, 0);
        expect(c.bookings, isEmpty);
        expect(callsBooking(api), isFalse);
        final input = find.byType(TextFormField);
        await tester.enterText(input, 'Can you confirm availability?');
        await tester.tap(find.byTooltip('Send message'));
        await tester.pumpAndSettle();
        expect(api.sends, 1);
        expect(find.text('Can you confirm availability?'), findsOneWidget);
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(find.text('Chat with Owner'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('Owner own listing has no self-chat action', (tester) async {
    final api = EnquiryApi();
    await detail.mountDetail(tester, api, own: true);
    expect(find.text('Chat with Owner'), findsNothing);
    expect(api.opens, 0);
  });

  testWidgets(
      'enquiry opening blocks duplicate taps and ignores a switched account',
      (tester) async {
    final api = EnquiryApi()..gate = Completer<dynamic>();
    final c = await detail.mountDetail(tester, api);
    await tester.ensureVisible(find.text('Chat with Owner'));
    await tester.tap(find.text('Chat with Owner'));
    await tester.pump();
    expect(find.text('Opening chat…'), findsOneWidget);
    await tester.tap(find.text('Opening chat…'));
    expect(api.opens, 1);
    c.profile = viewer('different-account');
    api.gate!.complete(api.conversation);
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsNothing);
  });

  testWidgets(
      'a failed listing enquiry can be retried without booking or losing the listing',
      (tester) async {
    final api = EnquiryApi()..fail = true;
    await detail.mountDetail(tester, api);
    await tester.ensureVisible(find.text('Chat with Owner'));
    await tester.tap(find.text('Chat with Owner'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open chat.'), findsOneWidget);
    expect(find.textContaining('PRIVATE'), findsNothing);
    expect(find.text('Demo camera'), findsWidgets);
    api.fail = false;
    await tester.tap(find.text('Chat with Owner'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsOneWidget);
    expect(api.opens, 2);
    expect(callsBooking(api), isFalse);
  });

  testWidgets('Owner inbox opens and labels enquiries without a booking',
      (tester) async {
    final api = EnquiryApi(owner: true);
    final c = LiveRentHubController(api)..profile = viewer('owner');
    addTearDown(c.dispose);
    await tester.pumpWidget(host(c, const LiveMessagesPage()));
    await tester.pumpAndSettle();
    expect(find.text('Listing enquiry ready'), findsOneWidget);
    expect(c.conversations.single.bookingCount, 0);
    await tester.tap(find.text('Alex Renter'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsOneWidget);
    expect(find.text('About: Demo camera'), findsOneWidget);
    expect(c.bookings, isEmpty);
  });

  testWidgets('enquiry notification opens chat without requesting a booking',
      (tester) async {
    final api = EnquiryApi(owner: true);
    final user = viewer('owner');
    final c = LiveRentHubController(api)..profile = user;
    final auth = AuthController(MockAuthRepository())..user = user;
    addTearDown(c.dispose);
    addTearDown(auth.dispose);
    await tester.pumpWidget(MultiProvider(
        providers: [
          ChangeNotifierProvider.value(value: c),
          ChangeNotifierProvider.value(value: auth),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
                body: Builder(
                    builder: (context) => TextButton(
                        onPressed: () => openRentHubNotification(
                            context,
                            const RentHubNotification(
                                id: 'NTF-ENQUIRY',
                                category: 'message',
                                title: 'New enquiry',
                                body: 'A renter has a question.',
                                entityId: 'THR-ENQUIRY',
                                entityType: 'thread',
                                read: true)),
                        child: const Text('Notification')))))));
    await tester.tap(find.text('Notification'));
    await tester.pumpAndSettle();
    expect(find.byType(LiveChatPage), findsOneWidget);
    expect(find.text('About: Demo camera'), findsOneWidget);
    expect(c.bookings, isEmpty);
    expect(callsBooking(api), isFalse);
    expect(tester.takeException(), isNull);
  });

  test('enquiry models accept absent booking IDs and preserve listing context',
      () {
    final api = EnquiryApi();
    final conversation = Conversation.fromJson(api.conversation);
    expect(conversation.bookingId, isEmpty);
    expect(conversation.isListingEnquiry, isTrue);
    expect(Message.fromJson(api.message('Question')).listingTitle, api.title);
    expect(
        NotificationTarget.fromJson({'kind': 'chat', 'threadId': 'THR-ENQUIRY'})
            .bookingId,
        isNull);
    expect(() => NotificationTarget.fromJson({'kind': 'booking'}),
        throwsFormatException);
  });
}

bool callsBooking(EnquiryApi api) => api.calls.any((call) =>
    call.$2.startsWith('/bookings') || call.$2.startsWith('/payments'));
