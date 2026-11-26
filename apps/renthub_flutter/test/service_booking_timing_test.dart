import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/core/network/api_client.dart';
import 'package:renthub_flutter/core/network/user_facing_error.dart';
import 'package:renthub_flutter/core/theme/app_theme.dart';
import 'package:renthub_flutter/features/live/live_appointments.dart';
import 'package:renthub_flutter/features/live/live_existing_booking_request.dart';
import 'package:renthub_flutter/features/live/live_service_start.dart';

Widget host(Widget child) => MaterialApp(
    theme: AppTheme.light,
    builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: const TextScaler.linear(1.5)),
        child: child!),
    home: Scaffold(body: child));

Future<void> chooseHour(WidgetTester tester, int index, String label) async {
  final field = find.byType(DropdownButton<int>).at(index);
  final dropdown = tester.widget<DropdownButton<int>>(field);
  final targetHour = dropdown.items!
      .firstWhere((item) => (item.child as Text).data == label)
      .value!;
  await tester.ensureVisible(field);
  await tester.pumpAndSettle();
  await tester.tap(field);
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
      find.text(label), targetHour < (dropdown.value ?? 0) ? -150 : 150,
      scrollable: find.byType(Scrollable).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(label).last);
  await tester.pumpAndSettle();
  expect(tester.widget<DropdownButton<int>>(field).value, targetHour);
}

void main() {
  for (final service in [false, true]) {
    for (final width in [360.0, 390.0]) {
      testWidgets(
          'available hours remain reachable after AM passes: service=$service width=$width',
          (tester) async {
        await tester.binding.setSurfaceSize(Size(width, 1000));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final day = DateTime(2026, 11, 26);
        TimeOfDay? selected;
        final now = DateTime.utc(2026, 11, 26, 4, 30); // 12:30 pm Malaysia.
        await tester.pumpWidget(host(Builder(
            builder: (context) => TextButton(
                child: const Text('Choose'),
                onPressed: () async {
                  if (service) {
                    selected = await chooseAvailableServiceTime(
                        context, day, const TimeOfDay(hour: 9, minute: 0),
                        clock: () => now);
                  } else {
                    selected = (await chooseRentalAppointments(context,
                            pickupDate: day,
                            returnDate: day,
                            pickup: const TimeOfDay(hour: 9, minute: 0),
                            returnTime: const TimeOfDay(hour: 18, minute: 0),
                            clock: () => now))
                        ?.pickup;
                  }
                }))));
        await tester.tap(find.text('Choose'));
        await tester.pumpAndSettle();
        expect(find.byType(DropdownButton<DayPeriod>), findsNothing);
        final hours = tester.widget<DropdownButton<int>>(
            find.byType(DropdownButton<int>).first);
        expect(
            hours.items!
                .where((row) => row.value! < 12)
                .every((row) => !row.enabled),
            isTrue);
        expect(
            hours.items!.firstWhere((row) => row.value == 13).enabled, isTrue);
        await chooseHour(tester, 0, '1 pm');
        await chooseHour(tester, 0, '12 pm');
        final minutes = tester.widget<DropdownButton<int>>(
            find.byType(DropdownButton<int>).at(1));
        expect(minutes.value, 31);
        expect(
            minutes.items!
                .where((row) => row.value! <= 30)
                .every((row) => !row.enabled),
            isTrue);
        await tester.ensureVisible(find.text('Save times'));
        await tester.tap(find.text('Save times'));
        await tester.pumpAndSettle();
        expect(selected, const TimeOfDay(hour: 12, minute: 31));
        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets('a midnight return remains reachable after a late pickup',
      (tester) async {
    RentalAppointmentSelection? selected;
    await tester.pumpWidget(host(Builder(
        builder: (context) => TextButton(
            child: const Text('Choose'),
            onPressed: () async {
              selected = await chooseRentalAppointments(context,
                  pickupDate: DateTime(2026, 11, 26),
                  returnDate: DateTime(2026, 11, 27),
                  pickup: const TimeOfDay(hour: 23, minute: 30),
                  returnTime: const TimeOfDay(hour: 14, minute: 7),
                  clock: () => DateTime.utc(2026, 11, 26, 14));
            }))));
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await chooseHour(tester, 2, '12 am');
    await tester.tap(find.text('Save times'));
    await tester.pumpAndSettle();
    expect(selected!.returnTime, const TimeOfDay(hour: 0, minute: 7));
  });

  for (final wait in [const Duration(hours: 1), const Duration(days: 1)]) {
    testWidgets('service start waits for $wait and prevents repeated taps',
        (tester) async {
      var now = DateTime.utc(2026, 11, 26, 1);
      final start = now.add(wait);
      final response = Completer<void>();
      var starts = 0;
      await tester.pumpWidget(host(ServiceStartButton(
          start: start,
          clock: () => now,
          onStart: () {
            starts++;
            return response.future;
          })));
      FilledButton button() =>
          tester.widget<FilledButton>(find.byType(FilledButton));
      expect(button().onPressed, isNull);
      expect(
          find.textContaining(
              'Available from ${serviceAppointmentText(start)}'),
          findsOneWidget);
      await tester.tap(find.text('Start Service'));
      expect(starts, 0);
      now = start;
      await tester.pump(const Duration(seconds: 30));
      expect(button().onPressed, isNotNull);
      await tester.tap(find.text('Start Service'));
      await tester.pump();
      expect(starts, 1);
      expect(button().onPressed, isNull);
      expect(find.text('Starting service'), findsOneWidget);
      await tester.tap(find.text('Starting service'));
      expect(starts, 1);
      response.complete();
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }

  testWidgets('service duplicate recovery opens the saved service request',
      (tester) async {
    const id = 'RH-SVC-2026-EXISTING';
    final error = ApiException(409, 'private',
        code: 'DUPLICATE_PENDING_BOOKING', details: const {'bookingId': id});
    expect(ExistingBookingRequest.fromError(error)?.bookingId, id);
    String? opened;
    await tester.pumpWidget(host(Builder(
        builder: (context) => TextButton(
            child: const Text('Submit'),
            onPressed: () =>
                offerExistingBookingRequest(context, error, onOpen: (id) async {
                  opened = id;
                })))));
    await tester.tap(find.text('Submit'));
    await tester.pumpAndSettle();
    expect(find.textContaining('service at overlapping times'), findsOneWidget);
    expect(opened, isNull);
    await tester.tap(find.text('View existing request'));
    await tester.pumpAndSettle();
    expect(opened, id);
    expect(
        UserFacingError.from(
                ApiException(409, 'private', code: 'SERVICE_START_TOO_EARLY'))
            .message,
        'Wait until the booked start time before starting this service.');
  });
}
