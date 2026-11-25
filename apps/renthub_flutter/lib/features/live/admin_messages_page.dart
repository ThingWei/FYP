import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../shared/models/domain_models.dart';
import 'live_renthub_controller.dart';
import 'live_case_inbox.dart';
import 'live_chat_page.dart';
import 'live_shared_pages.dart';
import '../../core/theme/app_theme.dart';

/// Uses the same case inbox and conversation store as participant Messaging.
class AdminMessagesPage extends StatefulWidget {
  const AdminMessagesPage({super.key});
  @override
  State<AdminMessagesPage> createState() => _AdminMessagesPageState();
}

class _AdminMessagesPageState extends State<AdminMessagesPage> {
  String? selected, title;
  int? boundAccount;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<LiveRentHubController>();
    if (boundAccount != c.accountGeneration) {
      boundAccount = c.accountGeneration;
      selected = null;
      title = null;
    }
    if (c.profile?.roles.contains(UserRole.admin) != true) {
      return const Scaffold(
          body: Center(child: Text('Administrator access required.')));
    }
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth < 1000) {
        return Scaffold(
            appBar: AppBar(title: const Text('Support inbox')),
            body:
                const CaseInbox(searchEnabled: true, adminPresentation: true));
      }
      return Scaffold(
          appBar: AppBar(title: const Text('Support inbox')),
          body: Row(children: [
            SizedBox(
                width: 340,
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('Case conversations',
                              style: TextStyle(fontWeight: FontWeight.w700))),
                      Expanded(
                          child: CaseInbox(
                              searchEnabled: true,
                              adminPresentation: true,
                              onSelected: (row) => setState(() {
                                    selected = '${row['id']}';
                                    title =
                                        '${row['listingTitle'] ?? 'Case conversation'}';
                                  }))),
                    ])),
            const VerticalDivider(width: 1),
            Expanded(
                child: selected == null
                    ? const ColoredBox(
                        color: AppColors.background,
                        child: Center(child: Text('Select a conversation')))
                    : LiveChatPage.forCase(
                        key: ValueKey((c.accountGeneration, selected)),
                        disputeId: selected!,
                        caseTitle: title!)),
          ]));
    });
  }
}
