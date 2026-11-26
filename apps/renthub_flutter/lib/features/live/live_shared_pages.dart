import 'marketplace_section.dart';
import 'live_case_inbox.dart';
import '../../shared/widgets/renthub_dialog.dart';
import 'live_reviews_list.dart';
export 'live_chat_page.dart';
import 'live_chat_page.dart';
import 'user_record_pagination.dart';
import 'live_trust_page.dart';
import '../../core/verification/mykad_draft.dart';
import '../../core/network/user_facing_error.dart';
import '../../core/validation/input_validation.dart';
import '../../core/validation/input_rules.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_theme.dart';
import '../../core/notifications/push_notification_service.dart';
import '../../modules/user/controllers/auth_controller.dart';
import '../../shared/models/domain_models.dart';
import '../../shared/widgets/account_components.dart';
import '../../shared/widgets/renthub_components.dart';
import 'live_renthub_controller.dart';
import 'live_location_picker.dart';
import 'live_location_field.dart';
import 'live_photo_widgets.dart';
import 'live_listing_photo_picker.dart';
import 'live_loyalty_page.dart';
import 'live_kyc_scanner_page.dart';
import 'driving_evidence_review.dart';
import 'live_identity_policy.dart';
import 'live_notification_navigation.dart';
import 'notification_preview.dart';

/// Refresh approval before protected actions; the Express API is authoritative.
Future<bool> ensureMarketplaceIdentity(BuildContext context,
    {required String action}) async {
  final controller = context.read<LiveRentHubController>();
  try {
    final profile = await controller.refreshIdentityProfile();
    if (!context.mounted) return false;
    if (marketplaceIdentityApproved(profile)) return true;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => rentHubDialog(
        icon: const Icon(Icons.verified_user_outlined),
        title: const Text('Identity verification required'),
        content: Text(marketplaceIdentityMessage(profile.mykadStatus, action)),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Not now')),
          FilledButton(
            onPressed: () => InputValidation.popIfValid(dialogContext, true),
            child: Text(profile.mykadStatus == 'pending'
                ? 'View verification status'
                : 'Verify MyKad'),
          ),
        ],
      ),
    );
    if (proceed != true || !context.mounted) return false;
    await Navigator.push<void>(context,
        MaterialPageRoute(builder: (_) => const LiveVerificationPage()));
    if (!context.mounted) return false;
    final updated = await controller.refreshIdentityProfile();
    return context.mounted && marketplaceIdentityApproved(updated);
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
        content: Text(
            'Could not check identity verification. Please try again. No booking or listing was submitted.'),
      ));
    }
    return false;
  }
}

class LiveMessagesPage extends StatefulWidget {
  const LiveMessagesPage({super.key, this.initialCases = false});
  final bool initialCases;

  @override
  State<LiveMessagesPage> createState() => _LiveMessagesPageState();
}

class _LiveMessagesPageState extends State<LiveMessagesPage> {
  bool cases = false;

  @override
  void initState() {
    super.initState();
    cases = widget.initialCases ||
        context
                .read<LiveRentHubController>()
                .profile
                ?.roles
                .contains(UserRole.admin) ==
            true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!cases) _refresh();
    });
  }

  Future<void> _refresh() async {
    try {
      if (cases) {
        await context
            .read<LiveRentHubController>()
            .loadUserRecords('case-conversations');
      } else {
        await context.read<LiveRentHubController>().refreshConversations();
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    final page = controller.userRecordPages['conversations'];
    final admin = controller.profile?.roles.contains(UserRole.admin) == true;
    if (cases) {
      return Scaffold(
          appBar: AppBar(title: const Text('Messages'), actions: [
            if (!admin)
              TextButton(
                  onPressed: () {
                    setState(() => cases = false);
                    _refresh();
                  },
                  child: const Text('Bookings')),
          ]),
          body: const CaseInbox());
    }
    return Scaffold(
      appBar: AppBar(
          title: const Text('Messages'),
          actions: [
            TextButton(
                onPressed: () => setState(() => cases = true),
                child: const Text('Cases'))
          ],
          bottom: const UserRecordToolbar(collection: 'conversations')),
      bottomNavigationBar:
          const UserRecordPagination(collection: 'conversations'),
      body: RefreshIndicator(
        onRefresh: _refresh,
        child: controller.conversations.isEmpty
            ? ListView(
                children: [
                  SizedBox(
                    height: MediaQuery.sizeOf(context).height * .68,
                    child: RentHubFeedbackState(
                      kind: page?.loading == true
                          ? FeedbackKind.loading
                          : page?.error == null
                              ? FeedbackKind.empty
                              : FeedbackKind.error,
                      title: page?.loading == true
                          ? 'Loading messages'
                          : page?.error == null
                              ? 'No conversations yet'
                              : 'Messages unavailable',
                      message: page?.error == null
                          ? 'Chat with an Owner from a listing, or open a conversation from your booking details.'
                          : friendlyError(page!.error!),
                      actionLabel: 'Refresh',
                      onAction: _refresh,
                    ),
                  ),
                ],
              )
            : ListView.separated(
                padding: const EdgeInsets.symmetric(vertical: 8),
                itemCount: controller.conversations.length,
                separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final conversation = controller.conversations[index];
                  return ListTile(
                    minVerticalPadding: 12,
                    leading: CircleAvatar(
                      child: Text(conversation.otherParticipantName[0]),
                    ),
                    title: Text(conversation.otherParticipantName,
                        style: TextStyle(
                            fontWeight: conversation.unreadCount > 0
                                ? FontWeight.w700
                                : FontWeight.w500)),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          conversation.bookingCount > 1
                              ? '${conversation.bookingCount} bookings'
                              : conversation.listingTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12),
                        ),
                        Text(
                          conversation.lastMessageText.isEmpty
                              ? conversation.bookingCount == 0
                                  ? 'Listing enquiry ready'
                                  : 'Booking conversation ready'
                              : conversation.lastMessageText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                    trailing: conversation.unreadCount == 0
                        ? const Icon(Icons.chevron_right)
                        : Badge(
                            label: Text('${conversation.unreadCount}'),
                            child: const Icon(Icons.chat_bubble_outline),
                          ),
                    onTap: () => Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => LiveChatPage(
                          conversation: conversation,
                        ),
                      ),
                    ).then((_) => _refresh()),
                  );
                },
              ),
      ),
    );
  }
}

class LiveNotificationsPage extends StatefulWidget {
  const LiveNotificationsPage({super.key, this.adminPresentation = false});
  final bool adminPresentation;

  @override
  State<LiveNotificationsPage> createState() => _LiveNotificationsPageState();
}

class _LiveNotificationsPageState extends State<LiveNotificationsPage> {
  String filter = 'all';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      await context.read<LiveRentHubController>().loadNotifications(
            category: filter == 'all' ? null : filter,
          );
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        bottom: widget.adminPresentation
            ? null
            : const UserRecordToolbar(collection: 'notifications'),
        actions: [
          TextButton(
            onPressed: controller.notifications.any((item) => !item.read)
                ? () => controller.markAllNotificationsRead()
                : null,
            child: const Text('Mark all read'),
          ),
          IconButton(
            tooltip: 'Clear all notifications',
            onPressed: controller.notifications.isEmpty
                ? null
                : () async {
                    final accepted = await confirmAction(
                      context,
                      title: 'Clear all notifications?',
                      message: 'This permanently removes your notifications.',
                      action: 'Clear All',
                      destructive: true,
                    );
                    if (accepted && context.mounted) {
                      await controller.clearNotifications();
                    }
                  },
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
        ],
      ),
      bottomNavigationBar: UserRecordPagination(
          collection: 'notifications',
          adminPresentation: widget.adminPresentation),
      body: Column(
        children: [
          SizedBox(
            height: 56,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              children: [
                for (final item in const [
                  ('all', 'All'),
                  ('booking', 'Bookings'),
                  ('message', 'Messages'),
                  ('payment', 'Payments'),
                  ('rental', 'Rentals'),
                  ('review', 'Reviews'),
                  ('dispute', 'Disputes'),
                  ('loyalty', 'Rewards'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      label: Text(item.$2),
                      selected: filter == item.$1,
                      onSelected: (_) {
                        setState(() => filter = item.$1);
                        _load();
                      },
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: RefreshIndicator(
              onRefresh: _load,
              child: controller.userRecordPages['notifications']?.loading ==
                          true &&
                      controller.notifications.isEmpty
                  ? const Center(child: CircularProgressIndicator())
                  : controller.notifications.isEmpty
                      ? ListView(
                          children: [
                            SizedBox(
                              height: MediaQuery.sizeOf(context).height * .6,
                              child: const RentHubFeedbackState(
                                kind: FeedbackKind.empty,
                                title: 'You’re all caught up',
                                message:
                                    'Booking and marketplace activity will appear here.',
                              ),
                            ),
                          ],
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.all(16),
                          itemCount: controller.notifications.length,
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final item = controller.notifications[index];
                            return Dismissible(
                              key: ValueKey(item.id),
                              direction: DismissDirection.endToStart,
                              onDismissed: (_) =>
                                  controller.removeNotification(item.id),
                              background: Container(
                                alignment: Alignment.centerRight,
                                padding: const EdgeInsets.only(right: 20),
                                color: AppColors.error,
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                ),
                              ),
                              child: MarketplaceSection(
                                color: item.read
                                    ? AppColors.background
                                    : AppColors.blueSurface,
                                child: ListTile(
                                  leading: Icon(
                                    switch (item.category) {
                                      'message' => Icons.chat_bubble_outline,
                                      'payment' => Icons.payments_outlined,
                                      'rental' => Icons.inventory_2_outlined,
                                      'review' => Icons.star_outline,
                                      'dispute' => Icons.gavel_outlined,
                                      'loyalty' => Icons.card_giftcard_outlined,
                                      'verification' =>
                                        Icons.verified_user_outlined,
                                      _ => Icons.receipt_long_outlined,
                                    },
                                    color: AppColors.primaryDark,
                                  ),
                                  title: NotificationPreview(
                                      key: ValueKey(
                                          '${controller.accountGeneration}:${item.id}'),
                                      title: item.title,
                                      body: item.body),
                                  trailing: item.read
                                      ? null
                                      : const Icon(
                                          Icons.circle,
                                          size: 10,
                                          color: AppColors.primary,
                                        ),
                                  onTap: () =>
                                      openRentHubNotification(context, item),
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ),
        ],
      ),
    );
  }
}

class LiveProfilePage extends StatelessWidget {
  const LiveProfilePage({
    super.key,
    required this.role,
    required this.canSwitch,
    required this.onSwitch,
    required this.onLogout,
    this.locationMapBuilder,
  });

  final String role;
  final bool canSwitch;
  final VoidCallback onSwitch;
  final Future<void> Function() onLogout;
  final LocationMapBuilder? locationMapBuilder;

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    final profile = controller.profile;
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    CircleAvatar(
                      radius: 36,
                      child: Text(
                        profile?.name.substring(0, 1).toUpperCase() ?? '?',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Text(
                      profile?.name ?? 'RentHub user',
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(profile?.email ?? ''),
                    const SizedBox(height: 8),
                    StatusBadge('$role account'),
                    const SizedBox(height: 8),
                    if (profile != null) TrustScoreLink(userId: profile.id),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('Edit profile'),
              subtitle: const Text('Name and contact details'),
              trailing: const Icon(Icons.chevron_right),
              onTap: profile == null
                  ? null
                  : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _LiveEditProfilePage(profile),
                        ),
                      ),
            ),
            ListTile(
              leading: const Icon(Icons.verified_user_outlined),
              title: const Text('Identity verification'),
              subtitle: Text(
                profile?.verificationStatus.replaceAll('_', ' ') ??
                    'unverified',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => const LiveVerificationPage(),
                ),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.drive_eta_outlined),
              title: const Text('Vehicle driving eligibility'),
              subtitle: Text(profile?.drivingEligibility.displayStatus
                      .replaceAll('_', ' ') ??
                  'unverified'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const LiveVerificationPage(driving: true),
                  )),
            ),
            ListTile(
              leading: const Icon(Icons.location_on_outlined),
              title: const Text('Saved addresses'),
              subtitle: Text(
                '${profile?.deliveryAddresses.length ?? 0} saved locations',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => _LiveAddressesPage(
                      locationMapBuilder: locationMapBuilder),
                ),
              ),
            ),
            ListTile(
                leading: const Icon(Icons.rate_review_outlined),
                title: const Text('My reviews'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push<void>(
                    context,
                    MaterialPageRoute(
                        builder: (_) => const LiveReviewsListPage()))),
            ListTile(
              leading: const Icon(Icons.settings_outlined),
              title: const Text('Application settings'),
              trailing: const Icon(Icons.chevron_right),
              onTap: profile == null
                  ? null
                  : () => Navigator.push<void>(
                        context,
                        MaterialPageRoute(
                          builder: (_) => _LiveSettingsPage(profile),
                        ),
                      ),
            ),
            ListTile(
              leading: const Icon(Icons.card_giftcard_outlined),
              title: const Text('Loyalty & Referrals'),
              subtitle: Text(
                '${controller.loyalty?.points ?? 0} points • Rewards and referral code',
              ),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push<void>(
                context,
                MaterialPageRoute(builder: (_) => const LiveLoyaltyPage()),
              ),
            ),
            if (canSwitch)
              ListTile(
                leading: const Icon(Icons.swap_horiz),
                title:
                    Text('Switch to ${role == 'Renter' ? 'Owner' : 'Renter'}'),
                onTap: onSwitch,
              ),
            const SizedBox(height: 16),
            OutlinedButton.icon(
              onPressed: () => confirmLogout(context, onLogout),
              icon: const Icon(Icons.logout),
              label: const Text('Log Out'),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveEditProfilePage extends StatefulWidget {
  const _LiveEditProfilePage(this.user);

  final User user;

  @override
  State<_LiveEditProfilePage> createState() => _LiveEditProfilePageState();
}

class _LiveEditProfilePageState extends State<_LiveEditProfilePage> {
  final formKey = GlobalKey<FormState>();
  late final name = TextEditingController(text: widget.user.name);
  late final phone = TextEditingController(text: widget.user.phone);
  bool saving = false;

  @override
  void dispose() {
    name.dispose();
    phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(formKey.currentState?.validate() ?? false)) return;
    setState(() => saving = true);
    try {
      await context.read<LiveRentHubController>().updateProfile(
            displayName: name.text,
            phone: phone.text,
          );
      if (mounted) Navigator.pop(context);
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Edit Profile')),
        body: SafeArea(
          child: Form(
            key: formKey,
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  controller: name,
                  decoration: (const InputDecoration(labelText: 'Display name'))
                      .copyWith(counterText: '', errorMaxLines: 3),
                  textInputAction: TextInputAction.next,
                  validator: InputValidation.compose(
                      InputRules.displayName.validate,
                      (value) => (value?.trim().length ?? 0) < 2
                          ? 'Enter at least 2 characters'
                          : null),
                  inputFormatters:
                      InputValidation.formatters(InputRules.displayName, name),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  maxLength: InputRules.displayName.maxLength,
                  maxLengthEnforcement: InputValidation.lengthEnforcement,
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: phone,
                  decoration: (const InputDecoration(
                    labelText: 'Phone number (optional)',
                    hintText: '+60 12-345 6789',
                  )).copyWith(counterText: '', errorMaxLines: 3),
                  keyboardType: TextInputType.phone,
                  validator: InputRules.phoneNumber.validate,
                  inputFormatters:
                      InputValidation.formatters(InputRules.phoneNumber, phone),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  maxLength: InputRules.phoneNumber.maxLength,
                  maxLengthEnforcement: InputValidation.lengthEnforcement,
                ),
                const SizedBox(height: 8),
                Text(
                  'Email is managed by your sign-in identity and cannot be changed here.',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: saving ? null : _save,
                  child: Text(saving ? 'Saving…' : 'Save Profile'),
                ),
              ],
            ),
          ),
        ),
      );
}

class _LiveAddressesPage extends StatelessWidget {
  const _LiveAddressesPage({this.locationMapBuilder});
  final LocationMapBuilder? locationMapBuilder;

  Future<void> _persist(
    BuildContext context,
    List<UserAddress> addresses,
  ) async {
    try {
      await context.read<LiveRentHubController>().updateAddresses(addresses);
    } catch (exception) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    }
  }

  Future<void> _add(BuildContext context,
      {UserAddress? initial, int? index}) async {
    final label = TextEditingController(text: initial?.label ?? 'Home');
    final line1 = TextEditingController(text: initial?.line1 ?? '');
    final city = TextEditingController(text: initial?.city ?? '');
    final state = TextEditingController(text: initial?.state ?? '');
    final postcode = TextEditingController(text: initial?.postcode ?? '');
    ListingLocationSelection? selection = initial?.mapLocation;
    final formKey = GlobalKey<FormState>();
    var saving = false;
    String? error;
    final route = DialogRoute<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialogContext) => StatefulBuilder(
            builder: (dialogContext, refresh) => rentHubDialog(
                  title: Text(initial == null
                      ? 'Add Malaysian address'
                      : 'Edit Malaysian address'),
                  content: SizedBox(
                      width: 440,
                      child: Form(
                          key: formKey,
                          child: SingleChildScrollView(
                              child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                LiveLocationField(
                                    mapBuilder: locationMapBuilder,
                                    api: ListingLocationApi(context
                                        .read<LiveRentHubController>()
                                        .api),
                                    controller: line1,
                                    value: selection,
                                    label: 'Address line',
                                    maxLength: 120,
                                    enabled: !saving,
                                    onChanged: (value) => refresh(() {
                                          selection = value;
                                          if (value != null) {
                                            city.text = value.city;
                                            state.text = value.state;
                                            postcode.text = value.postcode;
                                          }
                                        })),
                                for (final field in [
                                  (label, 'Label', 40),
                                  (city, 'City', 80),
                                  (state, 'State', 80),
                                  (postcode, 'Postcode', 5)
                                ]) ...[
                                  const SizedBox(height: 12),
                                  TextFormField(
                                      controller: field.$1,
                                      enabled: !saving,
                                      decoration: InputDecoration(
                                          labelText: field.$2,
                                          counterText: '',
                                          errorMaxLines: 3),
                                      maxLength: field.$3,
                                      keyboardType: field.$2 == 'Postcode'
                                          ? TextInputType.number
                                          : TextInputType.text,
                                      inputFormatters:
                                          InputValidation.formatters(
                                              InputRule(field.$2,
                                                  maxLength: field.$3,
                                                  kind: field.$2 == 'Postcode'
                                                      ? InputKind.digits
                                                      : InputKind.text),
                                              field.$1),
                                      onChanged: field.$2 == 'Label'
                                          ? null
                                          : (_) =>
                                              refresh(() => selection = null),
                                      validator: (value) => (value
                                                  ?.trim()
                                                  .isEmpty ??
                                              true)
                                          ? '${field.$2} is required'
                                          : field.$2 == 'Postcode' &&
                                                  !RegExp(r'^\d{5}$')
                                                      .hasMatch(value!)
                                              ? 'Enter a five-digit postcode'
                                              : null),
                                ],
                                if (error != null)
                                  Text(error!,
                                      style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .error)),
                              ])))),
                  actions: [
                    TextButton(
                        onPressed:
                            saving ? null : () => Navigator.pop(dialogContext),
                        child: const Text('Cancel')),
                    FilledButton(
                        onPressed: saving
                            ? null
                            : () async {
                                if (!formKey.currentState!.validate() ||
                                    selection == null) {
                                  return;
                                }
                                refresh(() {
                                  saving = true;
                                  error = null;
                                });
                                final controller =
                                    context.read<LiveRentHubController>();
                                final existing = [
                                  ...controller.profile!.addresses
                                ];
                                final added = UserAddress(
                                    id: initial?.automatic == true
                                        ? null
                                        : initial?.id,
                                    label: label.text.trim(),
                                    line1: line1.text.trim(),
                                    line2: initial?.line2 ?? '',
                                    city: city.text.trim(),
                                    state: state.text.trim(),
                                    postcode: postcode.text,
                                    latitude: selection!.point.latitude,
                                    longitude: selection!.point.longitude,
                                    isDefault:
                                        initial?.isDefault ?? existing.isEmpty);
                                if (index == null) {
                                  existing.add(added);
                                } else {
                                  existing[index] = added;
                                }
                                try {
                                  await controller.updateAddresses(existing);
                                  if (dialogContext.mounted) {
                                    Navigator.pop(dialogContext);
                                  }
                                } catch (exception) {
                                  if (dialogContext.mounted) {
                                    refresh(
                                        () => error = friendlyError(exception));
                                  }
                                } finally {
                                  if (dialogContext.mounted) {
                                    refresh(() => saving = false);
                                  }
                                }
                              },
                        child: Text(saving ? 'Saving…' : 'Save')),
                  ],
                )));
    await Navigator.of(context).push<void>(route);
    await route
        .completed; // Text controllers must outlive the closing animation.
    for (final controller in [label, line1, city, state, postcode]) {
      controller.dispose();
    }
  }

  Future<void> _setDefault(BuildContext context, int index) async {
    final addresses = context
        .read<LiveRentHubController>()
        .profile!
        .addresses
        .indexed
        .map((entry) => entry.$2.copyWith(isDefault: entry.$1 == index))
        .toList();
    await _persist(context, addresses);
  }

  Future<void> _remove(BuildContext context, int index) async {
    final accepted = await confirmAction(
      context,
      title: 'Remove saved address?',
      message: 'This address will be removed from your RentHub profile.',
      action: 'Remove',
      destructive: true,
    );
    if (!accepted || !context.mounted) return;
    final addresses = [
      ...context.read<LiveRentHubController>().profile!.addresses,
    ]..removeAt(index);
    if (addresses.isNotEmpty && !addresses.any((item) => item.isDefault)) {
      addresses[0] = addresses[0].copyWith(isDefault: true);
    }
    await _persist(context, addresses);
  }

  @override
  Widget build(BuildContext context) {
    final addresses =
        context.watch<LiveRentHubController>().profile?.deliveryAddresses ??
            const [];
    return Scaffold(
      appBar: AppBar(title: const Text('Saved Addresses')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.add),
        label: const Text('Add Address'),
      ),
      body: SafeArea(
        child: addresses.isEmpty
            ? const RentHubFeedbackState(
                kind: FeedbackKind.empty,
                title: 'No saved addresses',
                message: 'Add an address for delivery and service bookings.',
              )
            : ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                itemCount: addresses.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  final address = addresses[index];
                  return Card(
                    child: ListTile(
                      leading: Icon(
                        address.isDefault
                            ? Icons.home
                            : Icons.location_on_outlined,
                      ),
                      title: Text(address.label),
                      subtitle: Text(
                        '${address.line1}\n${address.postcode} ${address.city}, ${address.state}',
                      ),
                      isThreeLine: true,
                      trailing: address.automatic
                          ? Wrap(children: [
                              IconButton(
                                  tooltip: 'Save address details',
                                  icon: const Icon(
                                      Icons.edit_location_alt_outlined),
                                  onPressed: () =>
                                      _add(context, initial: address)),
                              IconButton(
                                  tooltip: 'Remove recent location',
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () async {
                                    final accepted = await confirmAction(
                                        context,
                                        title: 'Remove location?',
                                        message:
                                            'Remove this location from your profile?',
                                        action: 'Remove',
                                        destructive: true);
                                    if (!accepted || !context.mounted) return;
                                    try {
                                      await context
                                          .read<LiveRentHubController>()
                                          .removeRecentLocation(address.id!);
                                    } catch (e) {
                                      if (context.mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(SnackBar(
                                                content:
                                                    Text(friendlyError(e))));
                                      }
                                    }
                                  }),
                            ])
                          : PopupMenuButton<String>(
                              onSelected: (action) => action == 'edit'
                                  ? _add(context,
                                      initial: address, index: index)
                                  : action == 'default'
                                      ? _setDefault(context, index)
                                      : _remove(context, index),
                              itemBuilder: (_) => [
                                const PopupMenuItem(
                                    value: 'edit',
                                    child: Text('Edit and confirm pin')),
                                if (!address.isDefault)
                                  const PopupMenuItem(
                                    value: 'default',
                                    child: Text('Set as default'),
                                  ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Remove'),
                                ),
                              ],
                            ),
                    ),
                  );
                },
              ),
      ),
    );
  }
}

class _LiveSettingsPage extends StatefulWidget {
  const _LiveSettingsPage(this.user);

  final User user;

  @override
  State<_LiveSettingsPage> createState() => _LiveSettingsPageState();
}

class _LiveSettingsPageState extends State<_LiveSettingsPage> {
  late String language = widget.user.language;
  late bool push = widget.user.pushNotifications;
  late bool email = widget.user.emailNotifications;
  bool saving = false;
  bool deactivating = false;
  String? pushWarning;

  Future<void> _save() async {
    setState(() => saving = true);
    try {
      await context.read<LiveRentHubController>().updateAccountSettings(
            language: language,
            pushNotifications: push,
            emailNotifications: email,
          );
      if (mounted) {
        final service = context.read<LiveRentHubController>().pushNotifications;
        if ((!push && service?.state == PushRegistrationState.failed) ||
            (push &&
                (service == null ||
                    service.state != PushRegistrationState.registered))) {
          setState(() => pushWarning = service?.statusMessage ??
              'Phone push is not configured. In-app notifications remain available.');
        } else {
          Navigator.pop(context);
        }
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<void> _deactivate() async {
    final reason = TextEditingController();
    var confirmed = false;
    final accepted = await InputValidation.showFormDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => rentHubDialog(
          icon: const Icon(Icons.person_off_outlined, color: AppColors.error),
          title: const Text('Deactivate your account?'),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'You will be signed out, your active listings will be hidden, '
                  'and new access will be blocked. An administrator can reactivate '
                  'the account later.',
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: reason,
                  minLines: 2,
                  maxLines: 4,
                  maxLength: 500,
                  maxLengthEnforcement: InputValidation.lengthEnforcement,
                  onChanged: (_) => setDialogState(() {}),
                  decoration: (const InputDecoration(
                    labelText: 'Reason for leaving',
                    hintText: 'At least 5 characters',
                  )).copyWith(counterText: '', errorMaxLines: 3),
                  validator: InputRules.reasonForLeaving.validate,
                  inputFormatters: InputValidation.formatters(
                      InputRules.reasonForLeaving, reason),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                ),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: confirmed,
                  title: const Text(
                    'I understand that I will lose access immediately.',
                  ),
                  onChanged: (value) =>
                      setDialogState(() => confirmed = value ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Keep Account'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.error),
              onPressed: confirmed && reason.text.trim().length >= 5
                  ? () => InputValidation.popIfValid(dialogContext, true)
                  : null,
              child: const Text('Deactivate Account'),
            ),
          ],
        ),
      ),
    );
    if (accepted != true || !mounted) {
      reason.dispose();
      return;
    }
    setState(() => deactivating = true);
    try {
      await context
          .read<LiveRentHubController>()
          .deactivateAccount(reason.text);
      if (mounted) await context.read<AuthController>().logout();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(friendlyError(exception))),
        );
      }
    } finally {
      reason.dispose();
      if (mounted) setState(() => deactivating = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Application Settings')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              SwitchListTile(
                value: push,
                title: const Text('Push notifications'),
                subtitle: Text(context
                        .read<LiveRentHubController>()
                        .pushNotifications
                        ?.statusMessage ??
                    'Booking, message and rental updates. Phone push setup is not available on this device yet.'),
                onChanged:
                    saving ? null : (value) => setState(() => push = value),
              ),
              if (pushWarning != null)
                Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Text('Settings saved. $pushWarning')),
              SwitchListTile(
                value: email,
                title: const Text('Email notifications'),
                subtitle: const Text('Important account and payment updates'),
                onChanged:
                    saving ? null : (value) => setState(() => email = value),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: saving ? null : _save,
                child: Text(saving ? 'Saving…' : 'Save Settings'),
              ),
              const SizedBox(height: 32),
              Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppColors.error.withValues(alpha: .05),
                  border: Border.all(
                    color: AppColors.error.withValues(alpha: .25),
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Deactivate account',
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                            color: AppColors.error,
                            fontWeight: FontWeight.w700,
                          ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      'Account access is disabled immediately. You cannot '
                      'deactivate while a booking, rental, or dispute is open.',
                    ),
                    const SizedBox(height: 12),
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.error,
                        side: const BorderSide(color: AppColors.error),
                      ),
                      onPressed: deactivating ? null : _deactivate,
                      icon: const Icon(Icons.person_off_outlined),
                      label: Text(
                        deactivating ? 'Deactivating…' : 'Deactivate Account',
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
}

class MykadPairStatus extends StatelessWidget {
  const MykadPairStatus(
      {super.key,
      required this.checking,
      required this.matched,
      required this.message,
      required this.onRetry});
  final bool checking, matched;
  final String message;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
              checking
                  ? 'Checking the current front and back photos...'
                  : matched
                      ? 'Front and back numbers match. Administrator review is still required.'
                      : message.isEmpty
                          ? 'Check that the current front and back photos belong to the same MyKad.'
                          : message,
              style: TextStyle(
                  color:
                      matched ? AppColors.success : AppColors.secondaryText)),
          if (!matched)
            TextButton.icon(
              onPressed: checking ? null : onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('Check these two photos'),
            ),
        ],
      );
}

class _VerificationReviewUpdate extends StatelessWidget {
  const _VerificationReviewUpdate({required this.title, required this.message});
  final String title, message;
  @override
  Widget build(BuildContext context) => Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 12),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
            color: AppColors.blueSurface,
            borderRadius: BorderRadius.circular(12)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: Theme.of(context).textTheme.titleSmall),
          const SizedBox(height: 4),
          const Text('Update from RentHub verification',
              style: TextStyle(color: AppColors.secondaryText)),
          const SizedBox(height: 8),
          Text(message),
        ]),
      );
}

class LiveVerificationPage extends StatefulWidget {
  const LiveVerificationPage(
      {super.key, this.driving = false, this.holderPhotoPicker});
  final Future<String?> Function(BuildContext)? holderPhotoPicker;
  final bool driving;

  @override
  State<LiveVerificationPage> createState() => _LiveVerificationPageState();
}

class _LiveVerificationPageState extends State<LiveVerificationPage> {
  String documentType = 'mykad';
  @override
  void initState() {
    super.initState();
    documentType = widget.driving ? 'driving_licence' : 'mykad';
  }

  bool submitting = false;
  bool updatingLicence = false;
  String? holderPhotoRef;
  bool pickingHolder = false;
  Future<void> _pickHolderPhoto() async {
    if (pickingHolder || submitting) return;
    final c = context.read<LiveRentHubController>(),
        account = context.read<LiveRentHubController>().accountGeneration;
    final draft = draftGeneration;
    setState(() => pickingHolder = true);
    try {
      final custom = widget.holderPhotoPicker;
      final refs = custom == null
          ? await pickListingPhotos(context, 1,
              purpose: 'verification_holder_photo')
          : [await custom(context)].whereType<String>().toList();
      if (mounted &&
          account == c.accountGeneration &&
          draft == draftGeneration &&
          documentType == 'mykad' &&
          refs.isNotEmpty) {
        setState(() => holderPhotoRef = refs.single);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => pickingHolder = false);
    }
  }

  final MykadDraft mykadDraft = MykadDraft();
  final List<String> otherDocumentRefs = [];
  List<String> get documentRefs =>
      documentType == 'mykad' ? mykadDraft.references : otherDocumentRefs;
  int draftGeneration = 0;
  KycCapturedDocument? pendingCapture;
  String? pendingSide, pendingType;
  int pendingGeneration = 0, pendingSlotGeneration = 0;
  bool captureUploading = false;
  bool checkingPair = false;
  int pairRequestGeneration = 0;
  String pairGuidance = '';
  final DrivingEvidenceDraft licenceDraft = DrivingEvidenceDraft();
  bool checkingLicence = false;

  void _invalidateLicence() {
    licenceDraft.replace(
        documentType == 'driving_licence' && otherDocumentRefs.isNotEmpty
            ? otherDocumentRefs.first
            : null,
        licenceDraft.source);
    checkingLicence = false;
  }

  Future<void> _checkCurrentLicence() async {
    if (documentType != 'driving_licence' ||
        otherDocumentRefs.isEmpty ||
        checkingLicence) {
      return;
    }
    final generation = licenceDraft.generation;
    final reference = licenceDraft.reference!;
    final source = licenceDraft.source;
    setState(() => checkingLicence = true);
    try {
      final result = await context
          .read<LiveRentHubController>()
          .checkDrivingEvidence(reference, source)
          .timeout(const Duration(seconds: 100));
      if (!mounted || generation != licenceDraft.generation) return;
      if (!licenceDraft.accept(generation, result)) {
        throw const FormatException('Licence check unavailable');
      }
      setState(() {});
    } catch (_) {
      if (mounted && generation == licenceDraft.generation) {
        setState(() => licenceDraft.result = {
              'guidance':
                  'Licence check unavailable. Your photo is saved. Retry before submitting.'
            });
      }
    } finally {
      if (mounted && generation == licenceDraft.generation) {
        setState(() => checkingLicence = false);
      }
    }
  }

  void _invalidatePairRequest() {
    pairRequestGeneration++;
    checkingPair = false;
    pairGuidance = '';
  }

  Future<void> _checkCurrentPair() async {
    if (documentType != 'mykad' ||
        mykadDraft.references.length != 2 ||
        mykadDraft.pairChecked ||
        checkingPair) {
      return;
    }
    final slotGeneration = mykadDraft.generation;
    final references = mykadDraft.references;
    final requestGeneration = ++pairRequestGeneration;
    setState(() {
      checkingPair = true;
      pairGuidance = 'Checking the current front and back photos...';
    });
    try {
      final result = await context
          .read<LiveRentHubController>()
          .checkMykadPair(references[0], references[1])
          .timeout(const Duration(seconds: 100));
      if (!mounted ||
          documentType != 'mykad' ||
          requestGeneration != pairRequestGeneration ||
          slotGeneration != mykadDraft.generation) {
        return;
      }
      final responseRefs = result['documentRefs'];
      if (result['method'] != 'mykad-current-draft-pair-v1' ||
          responseRefs is! List ||
          responseRefs.any((ref) => ref is! String)) {
        throw const FormatException('Pair check unavailable');
      }
      final matched =
          result['accepted'] == true && result['status'] == 'matched';
      if (!mykadDraft.confirmPair(
          slotGeneration, List<String>.from(responseRefs),
          matched: matched)) {
        throw const FormatException('Pair check does not match current photos');
      }
      setState(() => pairGuidance = matched
          ? 'Front and back numbers match. Administrator review is still required.'
          : result['status'] == 'mismatched'
              ? 'The front and back IC numbers do not match. Replace the incorrect photo with the same MyKad.'
              : 'The current photos could not be matched. Retry or replace the unclear photo.');
    } catch (_) {
      if (mounted &&
          requestGeneration == pairRequestGeneration &&
          slotGeneration == mykadDraft.generation) {
        setState(() => pairGuidance =
            'The two photos could not be checked. Retry before submitting.');
      }
    } finally {
      if (mounted && requestGeneration == pairRequestGeneration) {
        setState(() => checkingPair = false);
      }
    }
  }

  int get requiredDocuments => documentType == 'mykad' ? 2 : 1;

  String get documentLabel => switch (documentType) {
        'mykad' => 'MyKad',
        'passport' => 'Passport',
        'driving_licence' => 'Driving Licence',
        _ => 'Identity document',
      };

  Future<void> _scanDocument() async {
    if (captureUploading || documentRefs.length >= requiredDocuments) return;
    final controller = context.read<LiveRentHubController>();
    final requestedSide = mykadDraft.nextSide;
    final frontReference = mykadDraft.front;
    final backReference = mykadDraft.back;
    final generation = draftGeneration;
    final slotGeneration = mykadDraft.generation;
    final typeAtStart = documentType;
    final side = documentType == 'mykad'
        ? (requestedSide == 'front' ? 'MyKad Front' : 'MyKad Back')
        : documentLabel;
    final captured = await Navigator.push<KycCapturedDocument>(
      context,
      MaterialPageRoute(
        builder: (_) => LiveKycScannerPage(
          documentType: documentType,
          sideLabel: side,
          expectedSide: documentType == 'mykad' ? requestedSide : null,
          requirePairMatch: documentType == 'mykad' &&
              requestedSide == 'front' &&
              backReference != null,
          validateCapture: (bytes, type) => controller.inspectVerificationFrame(
            bytes,
            type,
            expectedSide: type == 'mykad' ? requestedSide : null,
            frontDocumentRef: type == 'mykad' && requestedSide == 'back'
                ? frontReference
                : null,
            backDocumentRef: type == 'mykad' && requestedSide == 'front'
                ? backReference
                : null,
            licenceSource:
                type == 'driving_licence' ? licenceDraft.source : null,
            validateCapture: true,
          ),
          analyzeFrame: documentType == 'driving_licence'
              ? (_, __) async => {
                    'available': false,
                    'ready': false,
                    'guidance':
                        'Use manual capture for licence / MyJPJ evidence. Administrator review is required.'
                  }
              : (bytes, type) => controller.inspectVerificationFrame(
                    bytes,
                    type,
                    expectedSide: type == 'mykad' ? requestedSide : null,
                  ),
        ),
      ),
    );
    if (captured == null ||
        !mounted ||
        generation != draftGeneration ||
        typeAtStart != documentType) {
      return;
    }
    setState(() {
      pendingCapture = captured;
      pendingSide = requestedSide;
      pendingType = typeAtStart;
      pendingGeneration = generation;
      pendingSlotGeneration = slotGeneration;
    });
    await _uploadPendingCapture();
  }

  Future<void> _uploadPendingCapture() async {
    final captured = pendingCapture;
    if (captured == null ||
        captureUploading ||
        pendingGeneration != draftGeneration ||
        pendingType != documentType) {
      return;
    }
    final generation = pendingGeneration;
    final typeAtStart = pendingType;
    final requestedSide = pendingSide;
    final slotGeneration = pendingSlotGeneration;
    setState(() => captureUploading = true);
    try {
      final reference = await context
          .read<LiveRentHubController>()
          .uploadVerificationCapture(captured.bytes,
              filename: captured.filename);
      if (mounted &&
          generation == draftGeneration &&
          typeAtStart == documentType) {
        setState(() {
          if (documentType == 'mykad') {
            _invalidatePairRequest();
            mykadDraft.store(requestedSide!, reference, slotGeneration,
                matched: requestedSide == 'back');
          } else {
            otherDocumentRefs.add(reference);
            _invalidateLicence();
          }
          draftGeneration++;
          pendingCapture = null;
        });
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => captureUploading = false);
    }
    if (mounted) await _checkCurrentPair();
    if (mounted) await _checkCurrentLicence();
  }

  Future<void> _pickDocument() async {
    if (captureUploading || documentRefs.length >= requiredDocuments) return;
    final generation = draftGeneration;
    final slotGeneration = mykadDraft.generation;
    final requestedSide = mykadDraft.nextSide;
    final typeAtStart = documentType;
    try {
      final reference =
          await pickAndPreviewUpload(context, purpose: 'verification_document');
      if (reference != null &&
          mounted &&
          generation == draftGeneration &&
          typeAtStart == documentType) {
        setState(() {
          if (documentType == 'mykad') {
            _invalidatePairRequest();
            mykadDraft.store(requestedSide!, reference, slotGeneration);
          } else {
            otherDocumentRefs.add(reference);
            _invalidateLicence();
          }
          draftGeneration++;
          pendingCapture = null;
        });
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    }
    if (mounted) await _checkCurrentPair();
    if (mounted) await _checkCurrentLicence();
  }

  Future<void> _removeDocument(int index) async {
    final reference = documentRefs[index];
    final generation = draftGeneration;
    try {
      await context
          .read<LiveRentHubController>()
          .deleteUpload(reference, preserveInUse: true);
      if (mounted && generation == draftGeneration) {
        setState(() {
          if (documentType == 'mykad') {
            _invalidatePairRequest();
            mykadDraft.remove(reference);
          } else {
            otherDocumentRefs.remove(reference);
            _invalidateLicence();
          }
          draftGeneration++;
          pendingCapture = null;
        });
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    }
  }

  Future<void> _submit() async {
    if (submitting ||
        captureUploading ||
        checkingPair ||
        checkingLicence ||
        pickingHolder) {
      return;
    }
    if (documentType == 'mykad' && holderPhotoRef == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text(
              'Add a photo of you holding your MyKad for administrator review.')));
      return;
    }
    if (documentRefs.length != requiredDocuments) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                'Upload $requiredDocuments document image${requiredDocuments == 1 ? '' : 's'} first.')),
      );
      return;
    }
    if (documentType == 'mykad' && !mykadDraft.pairChecked) {
      await _checkCurrentPair();
      return; // Require an explicit submission after the new pair passes.
    }
    if (documentType == 'driving_licence' && !licenceDraft.canSubmit) {
      await _checkCurrentLicence();
      return;
    }
    if (documentType == 'driving_licence' &&
        context
                .read<LiveRentHubController>()
                .profile
                ?.drivingEligibility
                .status ==
            'approved') {
      final confirmed = await showDialog<bool>(
          context: context,
          builder: (dialogContext) => rentHubDialog(
                title: const Text('Submit updated driving evidence?'),
                content: const Text(
                    'Your previous review stays in history. Driving eligibility becomes pending until an administrator reviews the renewed licence or changed classes.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      child: const Text('Cancel')),
                  FilledButton(
                      onPressed: () =>
                          InputValidation.popIfValid(dialogContext, true),
                      child: const Text('Submit'))
                ],
              ));
      if (confirmed != true || !mounted) return;
    }
    setState(() => submitting = true);
    try {
      await context.read<LiveRentHubController>().submitIdentityVerification(
          documentType, documentRefs,
          holderPhotoRef: documentType == 'mykad' ? holderPhotoRef : null,
          licenceSource:
              documentType == 'driving_licence' ? licenceDraft.source : null);
      if (mounted) setState(() => updatingLicence = false);
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final profile = context.watch<LiveRentHubController>().profile;
    final status = profile?.mykadStatus ?? 'unverified';
    final eligibility =
        profile?.drivingEligibility ?? const DrivingEligibility();
    final selectedStatus =
        documentType == 'driving_licence' ? eligibility.displayStatus : status;
    final canSubmit = documentType == 'driving_licence'
        ? selectedStatus != 'pending' &&
            (selectedStatus != 'approved' || updatingLicence)
        : const [
            'unverified',
            'rejected',
            'resubmission_required',
            'expired',
          ].contains(selectedStatus);
    return Scaffold(
      appBar: AppBar(
          title: Text(documentType == 'driving_licence'
              ? 'Vehicle Driving Eligibility'
              : 'MyKad Identity Verification')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Icon(
                      Icons.verified_user_outlined,
                      size: 48,
                      color: AppColors.primary,
                    ),
                    const SizedBox(height: 12),
                    const Text('Identity Verification — MyKad'),
                    StatusBadge(status.replaceAll('_', ' ')),
                    const SizedBox(height: 16),
                    const Text('Vehicle Driving Eligibility'),
                    StatusBadge(eligibility.displayStatus.replaceAll('_', ' ')),
                    Text(
                        'Licence class: ${eligibility.licenceClasses.isEmpty ? 'Not reviewed' : eligibility.licenceClasses.join(', ')}'),
                    Text('Valid until: ${eligibility.validUntil}'),
                    if (eligibility.reviewNotes.isNotEmpty)
                      _VerificationReviewUpdate(
                          title: 'Driving licence review update',
                          message: eligibility.reviewNotes),
                    if (profile?.verificationDocuments
                            .containsKey('passport') ??
                        false)
                      Text(
                          'Legacy passport: ${profile!.verificationDocuments['passport']} (not required)'),
                    if (profile?.verificationReason.isNotEmpty ?? false) ...[
                      const SizedBox(height: 12),
                      _VerificationReviewUpdate(
                          title: 'MyKad review update',
                          message: profile!.verificationReason),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            DropdownButtonFormField<String>(
              initialValue: documentType,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Verification flow'),
              items: const [
                DropdownMenuItem(value: 'mykad', child: Text('MyKad')),
                DropdownMenuItem(
                  value: 'driving_licence',
                  child: Text('Driving licence / MyJPJ evidence',
                      maxLines: 1, overflow: TextOverflow.ellipsis),
                ),
              ],
              onChanged: submitting || captureUploading
                  ? null
                  : (value) => setState(() {
                        documentType = value ?? 'mykad';
                        holderPhotoRef = null;
                        updatingLicence = false;
                        _invalidatePairRequest();
                        mykadDraft.clear();
                        otherDocumentRefs.clear();
                        _invalidateLicence();
                        draftGeneration++;
                        pendingCapture = null;
                      }),
            ),
            const SizedBox(height: 16),
            if (canSubmit) ...[
              if (documentType == 'driving_licence' && updatingLicence)
                TextButton.icon(
                    icon: const Icon(Icons.close),
                    label: const Text('Cancel licence update'),
                    onPressed: submitting || captureUploading || checkingLicence
                        ? null
                        : () async {
                            if (documentRefs.isNotEmpty ||
                                pendingCapture != null) {
                              final discard = await confirmAction(context,
                                  title: 'Discard licence update?',
                                  message:
                                      'Your approved licence will stay unchanged.',
                                  action: 'Discard update');
                              if (!discard || !mounted) return;
                            }
                            setState(() {
                              updatingLicence = false;
                              otherDocumentRefs.clear();
                              pendingCapture = null;
                              draftGeneration++;
                              _invalidateLicence();
                            });
                          }),
              const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                      'Choose a clear JPEG, PNG or WebP photo up to 20 MB. Keep all document details visible.')),
              if (documentType == 'driving_licence') ...[
                DropdownButtonFormField<String>(
                  initialValue: licenceDraft.source,
                  isExpanded: true,
                  decoration:
                      const InputDecoration(labelText: 'Licence format'),
                  items: const [
                    DropdownMenuItem(
                        value: 'physical', child: Text('Physical licence')),
                    DropdownMenuItem(
                        value: 'myjpj', child: Text('MyJPJ digital licence')),
                  ],
                  onChanged: submitting || captureUploading
                      ? null
                      : (value) {
                          setState(() {
                            licenceDraft.source = value ?? 'physical';
                            _invalidateLicence();
                            draftGeneration++;
                          });
                          unawaited(_checkCurrentLicence());
                        },
                ),
                const SizedBox(height: 16),
              ],
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        documentType == 'driving_licence'
                            ? 'Capture driving evidence'
                            : 'Live MyKad camera scan',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 6),
                      Text(
                        documentType == 'driving_licence'
                            ? 'Provide your own full licence with its holder details, class and validity dates visible. MyJPJ licence screenshots are accepted. An administrator makes the final decision.'
                            : 'Scan your physical MyKad. Keep your name, IC number and address visible. Front and back numbers must match. Administrator review is still required.',
                        style: TextStyle(color: AppColors.secondaryText),
                      ),
                      const SizedBox(height: 12),
                      if (documentType != 'driving_licence' ||
                          licenceDraft.source == 'physical')
                        FilledButton.icon(
                          onPressed: submitting ||
                                  captureUploading ||
                                  documentRefs.length >= requiredDocuments
                              ? null
                              : _scanDocument,
                          icon: const Icon(Icons.document_scanner_outlined),
                          label: Text(
                            documentType == 'driving_licence'
                                ? 'Scan licence'
                                : documentRefs.isEmpty
                                    ? 'Start Live Scan'
                                    : 'Scan Next Side',
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (pendingCapture != null) ...[
                const SizedBox(height: 12),
                KycCaptureUploadRetry(
                    bytes: pendingCapture!.bytes,
                    uploading: captureUploading,
                    onRetry: _uploadPendingCapture),
              ],
              const SizedBox(height: 8),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.image_outlined),
                title: Text(
                  '${documentRefs.length} of $requiredDocuments document images uploaded',
                ),
                subtitle: Text(
                  documentType == 'driving_licence'
                      ? 'Upload a clear licence image. MyJPJ: show the full digital licence, not only a QR code. Files remain protected.'
                      : 'Upload a clear photo. Your documents stay private.',
                ),
                trailing: documentRefs.length < requiredDocuments
                    ? IconButton(
                        tooltip: 'Upload document image',
                        onPressed: submitting || captureUploading
                            ? null
                            : _pickDocument,
                        icon: const Icon(Icons.add_photo_alternate_outlined),
                      )
                    : const Icon(Icons.check_circle, color: AppColors.success),
              ),
              for (var index = 0; index < documentRefs.length; index++)
                PhotoAttachmentTile(
                  reference: documentRefs[index],
                  label: documentType == 'mykad'
                      ? (mykadDraft.sideOf(documentRefs[index]) == 'front'
                          ? 'MyKad front'
                          : 'MyKad back')
                      : 'Driving licence / MyJPJ evidence',
                  onRemove: submitting || captureUploading
                      ? null
                      : () => _removeDocument(index),
                ),
              const SizedBox(height: 16),
              if (documentType == 'driving_licence' &&
                  documentRefs.isNotEmpty) ...[
                DrivingEvidenceReview(
                    result: licenceDraft.result,
                    checking: checkingLicence,
                    onRetry: _checkCurrentLicence),
                const SizedBox(height: 16),
              ],
              if (documentType == 'mykad')
                Card(
                    child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text('Photo of you holding your MyKad',
                                  style:
                                      Theme.of(context).textTheme.titleMedium),
                              const Text(
                                  'Show your face and MyKad clearly. Only you and administrators can view this photo.'),
                              if (holderPhotoRef != null)
                                PhotoAttachmentTile(
                                    reference: holderPhotoRef!,
                                    label: 'You holding your MyKad',
                                    onRemove: submitting || pickingHolder
                                        ? null
                                        : () => setState(
                                            () => holderPhotoRef = null)),
                              OutlinedButton.icon(
                                  onPressed: submitting ||
                                          captureUploading ||
                                          pickingHolder
                                      ? null
                                      : _pickHolderPhoto,
                                  icon: const Icon(Icons.add_a_photo_outlined),
                                  label: Text(pickingHolder
                                      ? 'Adding photo...'
                                      : holderPhotoRef == null
                                          ? 'Add holder photo'
                                          : 'Replace holder photo')),
                            ]))),
              if (documentType == 'mykad' && documentRefs.length == 2) ...[
                MykadPairStatus(
                  checking: checkingPair,
                  matched: mykadDraft.pairChecked,
                  message: pairGuidance,
                  onRetry: _checkCurrentPair,
                ),
                const SizedBox(height: 16),
              ],
              FilledButton.icon(
                onPressed: submitting ||
                        captureUploading ||
                        checkingPair ||
                        checkingLicence ||
                        documentRefs.length != requiredDocuments ||
                        (documentType == 'mykad' &&
                            (!mykadDraft.pairChecked ||
                                holderPhotoRef == null ||
                                pickingHolder)) ||
                        (documentType == 'driving_licence' &&
                            !licenceDraft.canSubmit)
                    ? null
                    : _submit,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                  submitting ? 'Submitting…' : 'Submit for Review',
                ),
              ),
            ] else if (selectedStatus == 'pending')
              RentHubFeedbackState(
                kind: FeedbackKind.loading,
                title: '$documentLabel review in progress',
                message:
                    'An administrator will review the submitted document images and verification details.',
              )
            else ...[
              RentHubFeedbackState(
                kind: FeedbackKind.success,
                title: '$documentLabel verified',
                message: documentType == 'driving_licence'
                    ? 'Driving eligibility is approved. Vehicle requests still require approved MyKad, valid dates and any listing-specific licence class.'
                    : 'Your identity verification badge is active across RentHub.',
              ),
              if (documentType == 'driving_licence' &&
                  selectedStatus == 'approved')
                OutlinedButton.icon(
                    onPressed: () => setState(() => updatingLicence = true),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('Update licence')),
            ],
          ],
        ),
      ),
    );
  }
}
