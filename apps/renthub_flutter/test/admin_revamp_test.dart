import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:renthub_flutter/features/live/admin_messages_page.dart';
import 'package:renthub_flutter/features/live/admin_case_workspace.dart';
import 'package:renthub_flutter/features/live/live_case_inbox.dart';
import 'package:renthub_flutter/features/live/live_chat_page.dart';
import 'package:renthub_flutter/features/live/live_renthub_controller.dart';
import 'package:renthub_flutter/shared/models/domain_models.dart';
import 'ux_enhancement_test.dart' as messages;
import 'admin_usability_test.dart' as admin;
import 'admin_case_workspace_test.dart' as cases;
import 'booking_case_usability_test.dart' as fixture;

void main() {
  for (final width in [360.0, 390.0, 1024.0, 1440.0]) {
    testWidgets(
        'admin inbox keeps desktop conversation context and mobile navigation at $width',
        (t) async {
      await t.binding.setSurfaceSize(Size(width, 1000));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final c = LiveRentHubController(messages.UxApi())
        ..profile = User.fromJson(admin.adminUser);
      addTearDown(c.dispose);
      await t.pumpWidget(
          fixture.host(const AdminMessagesPage(), controller: c, scale: 1.5));
      await t.pumpAndSettle();
      expect(find.text('Search conversations'), findsOneWidget);
      await t.tap(find.text('Camera case'));
      await t.pumpAndSettle();
      expect(find.byType(LiveChatPage), findsOneWidget);
      if (width >= 1000) expect(find.byType(CaseInbox), findsOneWidget);
      expect(t.takeException(), isNull);
      await t.pumpWidget(const SizedBox.shrink());
    });
  }
  testWidgets(
      'case actions omit the persisted stage and label review notes as private',
      (t) async {
    final api = cases.CaseApi();
    final c = LiveRentHubController(api)
      ..profile = User.fromJson(admin.adminUser);
    addTearDown(c.dispose);
    await t.pumpWidget(fixture.host(
        const AdminCaseWorkspace(disputeId: 'RH-DSP-CASE'),
        controller: c));
    await t.pumpAndSettle();
    await t.tap(find.text('Decision'));
    await t.pumpAndSettle();
    await t.tap(find.text('Request evidence'));
    await t.pumpAndSettle();
    expect(find.text('Start review'), findsNothing);
    expect(find.text('Private review note'), findsWidgets);
    expect(t.takeException(), isNull);
  });
}
