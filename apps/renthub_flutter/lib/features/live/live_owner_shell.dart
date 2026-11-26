import 'marketplace_section.dart';
import 'live_owner_listing_filters.dart';
import '../../shared/widgets/async_action_button.dart';
import '../../shared/widgets/blocking_progress.dart';
import 'live_booking_listing_link.dart';
import 'live_listing_delete.dart';
import 'live_owner_listing_details.dart';
import 'live_listing_gallery.dart';
import 'live_listing_photo_viewer.dart';
import 'live_rental_reviews.dart';
import 'live_value_pickers.dart';
import 'live_contact_profile.dart';
import 'live_appointments.dart';
import 'live_service_start.dart';
import 'live_owner_attention.dart';
import '../../shared/widgets/renthub_action_group.dart';
import '../../shared/widgets/section_help.dart';
import 'live_booking_summary.dart';
import 'live_booking_chat.dart';
import 'live_notification_icon.dart';
import 'live_booking_filters.dart';
import '../../shared/widgets/renthub_dialog.dart';
import 'live_condition_record_page.dart';
import 'live_rental_progress.dart';
import 'live_handover_receipt.dart';
import 'live_overdue_rental.dart';
import 'live_reviews_list.dart';
import 'user_record_pagination.dart';
import 'live_trust_page.dart';
import '../../shared/widgets/trust_indicator.dart';
import '../../core/trust/trust_profile.dart';
import 'live_price_suggestion.dart';
import '../../core/pricing/price_origin_draft.dart';
import '../../core/validation/product_identity_validation.dart';
import 'live_catalog_picker.dart';
import 'live_location_picker.dart';
import 'live_location_field.dart';
import 'live_booking_locations.dart';
import 'live_booking_charges.dart';
import 'live_booking_workspace.dart';
import 'package:latlong2/latlong.dart';
import '../../core/network/user_facing_error.dart';
import '../../core/network/api_client.dart';
import '../../core/validation/input_validation.dart';
import '../../core/validation/input_rules.dart';
import 'dart:async';

import 'package:flutter/material.dart';
import '../../shared/widgets/renthub_quick_action_bar.dart';
import 'package:provider/provider.dart';

import '../../core/constants/renthub_categories.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/calendar_date.dart';
import '../../shared/models/domain_models.dart';
import '../../shared/widgets/account_components.dart';
import '../../shared/widgets/renthub_components.dart';
import '../renter/booking/booking_flow.dart' show formatDateRange, formatMoney;
import 'live_renthub_controller.dart';
import 'live_photo_widgets.dart';
import 'live_listing_photo_picker.dart';
import 'live_agreement.dart';
import 'live_dispute_page.dart';
import 'live_shared_pages.dart';

class LiveOwnerShell extends StatefulWidget {
  const LiveOwnerShell({
    super.key,
    required this.canSwitch,
    required this.onSwitchRole,
    required this.onLogout,
  });

  final bool canSwitch;
  final VoidCallback onSwitchRole;
  final Future<void> Function() onLogout;

  @override
  State<LiveOwnerShell> createState() => _LiveOwnerShellState();
}

class _LiveOwnerShellState extends State<LiveOwnerShell> {
  int index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      await context.read<LiveRentHubController>().loadOwner();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    final pages = [
      LiveOwnerDashboard(onOpenRequests: () => setState(() => index = 2)),
      const LiveOwnerListingsPage(),
      const LiveOwnerRequestsPage(),
      const LiveMessagesPage(),
      LiveProfilePage(
        role: 'Owner',
        canSwitch: widget.canSwitch,
        onSwitch: widget.onSwitchRole,
        onLogout: widget.onLogout,
      ),
    ];
    return Scaffold(
      body: controller.ownerWorkspace.loading &&
              !controller.ownerWorkspace.loaded
          ? const SafeArea(
              child: RentHubFeedbackState(
                kind: FeedbackKind.loading,
                title: 'Loading Owner workspace',
                message: 'Getting your listings and requests ready…',
              ),
            )
          : controller.ownerWorkspace.error != null &&
                  !controller.ownerWorkspace.loaded
              ? SafeArea(
                  child: RentHubFeedbackState(
                    kind: FeedbackKind.error,
                    title: UserFacingError.from(controller.ownerWorkspace.error)
                        .title,
                    message: friendlyError(controller.ownerWorkspace.error!),
                    actionLabel: controller.ownerWorkspace.error
                                is ApiException &&
                            (controller.ownerWorkspace.error as ApiException)
                                    .status ==
                                401
                        ? 'Sign in again'
                        : 'Try Again',
                    onAction: controller.ownerWorkspace.error is ApiException &&
                            (controller.ownerWorkspace.error as ApiException)
                                    .status ==
                                401
                        ? widget.onLogout
                        : _load,
                  ),
                )
              : IndexedStack(index: index, children: pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (value) {
          setState(() => index = value);
          unawaited(controller.refreshNotificationUnread());
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.dashboard_outlined,
                semanticLabel: 'Owner dashboard'),
            label: 'Home',
            tooltip: 'Owner dashboard',
          ),
          NavigationDestination(
            icon: LiveActivityIcon(
                activity: NavigationActivity.listings,
                icon: Icons.inventory_2_outlined),
            label: 'Listings',
          ),
          NavigationDestination(
            icon: LiveActivityIcon(
                activity: NavigationActivity.requests,
                icon: Icons.assignment_outlined),
            label: 'Requests',
          ),
          NavigationDestination(
            icon: LiveActivityIcon(
                activity: NavigationActivity.messages,
                icon: Icons.chat_bubble_outline),
            label: 'Messages',
          ),
          NavigationDestination(
            icon: Icon(Icons.person_outline),
            label: 'Profile',
          ),
        ],
      ),
    );
  }
}

class LiveOwnerDashboard extends StatelessWidget {
  const LiveOwnerDashboard({super.key, required this.onOpenRequests});

  final VoidCallback onOpenRequests;

  Future<void> _flag(BuildContext context, Review review) async {
    final reason = TextEditingController();
    final accepted = await InputValidation.showFormDialog<bool>(
      context: context,
      builder: (context) => rentHubDialog(
        title: const Text('Flag suspicious review?'),
        content: TextFormField(
          controller: reason,
          minLines: 2,
          maxLines: 4,
          decoration: (const InputDecoration(
            labelText: 'Reason for administrator review',
          )).copyWith(counterText: '', errorMaxLines: 3),
          validator: InputRules.reasonForAdministratorReview.validate,
          inputFormatters: InputValidation.formatters(
              InputRules.reasonForAdministratorReview, reason),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          maxLength: InputRules.reasonForAdministratorReview.maxLength,
          maxLengthEnforcement: InputValidation.lengthEnforcement,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => InputValidation.popIfValid(context, true),
            child: const Text('Submit Flag'),
          ),
        ],
      ),
    );
    if (accepted == true && reason.text.trim().length >= 5 && context.mounted) {
      try {
        await context
            .read<LiveRentHubController>()
            .flagReview(review.id, reason.text);
      } catch (exception) {
        if (context.mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
        }
      }
    }
    reason.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    final pending = controller.ownerActivitySummary['pending'] ??
        controller.ownerBookings
            .where((item) =>
                item.displayStatus == 'pending' &&
                item.paymentStatus == 'authorized')
            .length;
    final active = controller.ownerActivitySummary['activeOrders'] ??
        controller.ownerRentals
            .where((item) => ['active', 'overdue'].contains(item.status))
            .length;
    final overdue = controller.ownerActivitySummary['overdueReturns'] ??
        controller.ownerRentals.where((r) => r.hasOverdueReturn).length;
    return Scaffold(
      appBar: AppBar(
        title: const RentHubLogo(),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => const LiveNotificationsPage(),
              ),
            ),
            icon: const LiveNotificationIcon(),
          ),
        ],
      ),
      body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
              width: 1100,
              child: RefreshIndicator(
                onRefresh: controller.loadOwner,
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    RentHubSectionHeader(
                      'Welcome, ${controller.profile?.name ?? 'Owner'}',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                    const SizedBox(height: 20),
                    _OwnerMetrics(
                      children: [
                        _LiveMetric(
                          'My listings',
                          '${controller.ownerActivitySummary['listings'] ?? controller.ownerListings.length}',
                          Icons.inventory_2_outlined,
                        ),
                        _LiveMetric(
                            'Pending requests', '$pending', Icons.schedule),
                        _LiveMetric('Active orders', '$active',
                            Icons.local_shipping_outlined),
                        _LiveMetric(
                          'Owner trust score',
                          controller.profile?.trustProfile.owner.application
                                      .established ==
                                  true
                              ? '${controller.profile!.trustProfile.owner.application.score}%'
                              : controller.profile?.trustProfile.owner
                                      .application.label ??
                                  '—',
                          onTap: controller.profile == null
                              ? null
                              : () => openTrustDetails(
                                  context, controller.profile!.id,
                                  role: 'owner'),
                          Icons.verified_user_outlined,
                          leading: TrustIndicator(
                              cohort: controller.profile?.trustProfile.owner
                                      .application ??
                                  const TrustCohort(),
                              size: 40),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    OwnerAttentionCards(
                        pending: pending,
                        overdue: overdue,
                        onRequests: onOpenRequests,
                        onOverdue: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const LiveOwnerOrdersPage(
                                    overdueOnly: true)))),
                    const SizedBox(height: 16),
                    Text('Rental and service actions',
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    if (controller.ownerRentals.isEmpty)
                      const MarketplaceSection(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child: Text('No active rental or service actions.'),
                        ),
                      )
                    else
                      for (final rental in controller.ownerRentals.take(3))
                        _OwnerRentalCard(
                            key: ValueKey(rental.id), rental: rental),
                    TextButton(
                        onPressed: () => Navigator.push<void>(
                            context,
                            MaterialPageRoute(
                                builder: (_) => const LiveOwnerOrdersPage())),
                        child: const Text('View all orders')),
                    const SizedBox(height: 20),
                    Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 16,
                        children: [
                          Text('Reviews received',
                              style: Theme.of(context).textTheme.titleMedium),
                          TextButton(
                              onPressed: () => Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => LiveReviewsListPage(
                                          received: true,
                                          onFlag: (review) =>
                                              _flag(context, review)))),
                              child: const Text('View all reviews'))
                        ]),
                    const SizedBox(height: 8),
                    if (controller.receivedReviews.isEmpty)
                      const MarketplaceSection(
                        child: Padding(
                          padding: EdgeInsets.all(20),
                          child:
                              Text('Completed-order reviews will appear here.'),
                        ),
                      )
                    else
                      for (final review in controller.receivedReviews.take(3))
                        MarketplaceSection(
                          child: ListTile(
                            dense: true,
                            title: Text(review.authorName,
                                style: Theme.of(context).textTheme.titleSmall),
                            subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(children: [
                                    for (var star = 1; star <= 5; star++)
                                      Icon(
                                          star <= review.rating
                                              ? Icons.star
                                              : Icons.star_outline,
                                          size: 16,
                                          color: AppColors.warning)
                                  ]),
                                  Text(review.listingTitle,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                  Text(review.text,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall),
                                ]),
                            trailing: review.flagged
                                ? const StatusBadge('Flagged')
                                : IconButton(
                                    tooltip: 'Flag suspicious review',
                                    onPressed: () => _flag(context, review),
                                    icon: const Icon(Icons.flag_outlined),
                                  ),
                          ),
                        ),
                  ],
                ),
              ))),
    );
  }
}

class _OwnerMetrics extends StatelessWidget {
  const _OwnerMetrics({required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) => OwnerMetricGrid(children: children);
}

class _LiveMetric extends StatelessWidget {
  const _LiveMetric(this.label, this.value, this.icon,
      {this.onTap, this.leading});
  final Widget? leading;
  final VoidCallback? onTap;

  final String label, value;
  final IconData icon;

  @override
  Widget build(BuildContext context) => OwnerMetricCard(
      label: label, value: value, icon: icon, leading: leading, onTap: onTap);
}

class LiveOwnerListingsPage extends StatelessWidget {
  const LiveOwnerListingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    return Scaffold(
      appBar: AppBar(
          title: const Text('My Listings'),
          bottom: const UserRecordToolbar(collection: 'owner-listings')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet<void>(
          context: context,
          showDragHandle: true,
          builder: (sheetContext) => Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('Create listing',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                FilledButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LiveListingForm(isService: false),
                      ),
                    );
                  },
                  icon: const Icon(Icons.inventory_2_outlined),
                  label: const Text('Physical Item'),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(sheetContext);
                    Navigator.push<void>(
                      context,
                      MaterialPageRoute(
                        builder: (_) => const LiveListingForm(isService: true),
                      ),
                    );
                  },
                  icon: const Icon(Icons.design_services_outlined),
                  label: const Text('Service'),
                ),
              ],
            ),
          ),
        ),
        icon: const Icon(Icons.add),
        label: const Text('New Listing'),
      ),
      bottomNavigationBar:
          const UserRecordPagination(collection: 'owner-listings'),
      body: Column(children: [
        const OwnerListingFilters(),
        Expanded(
            child: RefreshIndicator(
          onRefresh: controller.loadOwner,
          child: controller.ownerListings.isEmpty
              ? ListView(
                  children: [
                    SizedBox(
                      height: 520,
                      child: RentHubFeedbackState(
                        kind: FeedbackKind.empty,
                        title: controller.ownerListingFilters.isEmpty
                            ? 'No listings yet'
                            : 'No matching listings',
                        message: controller.ownerListingFilters.isEmpty
                            ? 'Create an item or service listing to begin.'
                            : 'Try another search or reset the filters.',
                      ),
                    ),
                  ],
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: controller.ownerListings.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final listing = controller.ownerListings[index];
                    return MarketplaceSection(
                      child: ListTile(
                        onTap: () async {
                          Future<void> edit(Listing current) =>
                              Navigator.push<void>(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => LiveListingForm(
                                          isService: current.isService,
                                          listing: current)));
                          if (listing.status == 'draft') {
                            await edit(listing);
                          } else if (context.mounted) {
                            await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                    builder: (_) => LiveOwnerListingDetailsPage(
                                        initial: listing, onEdit: edit)));
                          }
                        },
                        leading:
                            ListingRowThumbnail(listing: listing, size: 56),
                        title: Text(listing.title.trim().isEmpty
                            ? 'Untitled listing'
                            : listing.title),
                        subtitle: Text(
                          '${listing.dailyPrice > 0 ? formatMoney(listing.dailyPrice) : 'Price not set'} · ${listing.status.replaceAll('_', ' ')}'
                          '${listing.promotionActive ? '\n${listing.promotionLabel} · ${listing.promotionDiscountPercent.toStringAsFixed(0)}% off' : ''}'
                          '${listing.itemVerificationOutcome.isNotEmpty && !listing.isService ? '\n${listing.itemPhotoCheckLabel}' : ''}',
                        ),
                        isThreeLine: listing.promotionActive ||
                            listing.itemVerificationOutcome.isNotEmpty,
                        trailing: PopupMenuButton<String>(
                          onSelected: (value) async {
                            if (value == 'edit') {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LiveListingForm(
                                    isService: listing.isService,
                                    listing: listing,
                                  ),
                                ),
                              );
                            } else if (value == 'availability' &&
                                listing.status == 'active') {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LiveAvailabilityPage(listing),
                                ),
                              );
                            } else if (value == 'promotion') {
                              await Navigator.push<void>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => LivePromotionPage(listing),
                                ),
                              );
                            } else if (value == 'delete') {
                              await confirmListingDeletion(context, listing);
                            } else if (value == 'deactivate') {
                              final accepted = await confirmAction(
                                context,
                                title: 'Deactivate listing?',
                                message:
                                    'The listing will no longer appear in renter discovery.',
                                action: 'Deactivate',
                                destructive: true,
                              );
                              if (accepted && context.mounted) {
                                await controller.deactivateListing(listing.id);
                              }
                            }
                          },
                          itemBuilder: (_) => [
                            if (!['pending_review', 'inactive']
                                .contains(listing.status))
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit listing'),
                              ),
                            if (listing.status == 'active')
                              const PopupMenuItem(
                                value: 'availability',
                                child: Text('Availability'),
                              ),
                            const PopupMenuItem(
                              value: 'promotion',
                              child: Text('Promotion'),
                            ),
                            if (listing.status != 'inactive')
                              const PopupMenuItem(
                                value: 'deactivate',
                                child: Text('Deactivate'),
                              ),
                            PopupMenuItem(
                              value: 'delete',
                              enabled: listing.canDelete,
                              child: Tooltip(
                                message: listing.deleteReason,
                                child: const Text('Delete listing'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        )),
      ]),
    );
  }
}

class LiveListingForm extends StatefulWidget {
  const LiveListingForm({
    super.key,
    required this.isService,
    this.listing,
    this.locationMapBuilder,
  });

  final bool isService;
  final Listing? listing;
  final LocationMapBuilder? locationMapBuilder;

  @override
  State<LiveListingForm> createState() => _LiveListingFormState();
}

class _LiveListingFormState extends State<LiveListingForm> {
  final formKey = GlobalKey<FormState>();
  final brandFieldKey = GlobalKey<FormFieldState<String>>();
  final modelFieldKey = GlobalKey<FormFieldState<String>>();
  final ageFieldKey = GlobalKey<FormFieldState<String>>();
  final daysFieldKey = GlobalKey<FormFieldState<String>>();
  final priceFocus = FocusNode();
  late final title = TextEditingController(text: widget.listing?.title);
  late final description =
      TextEditingController(text: widget.listing?.description);
  late final price = TextEditingController(
    text: (widget.listing?.dailyPrice ?? 0) > 0
        ? widget.listing!.dailyPrice.toStringAsFixed(2)
        : null,
  );
  late final location = TextEditingController(
    text: widget.listing?.locationDetails?.label ??
        widget.listing?.location ??
        'Kuala Lumpur',
  );
  late String venueMode = widget.listing?.venueMode ?? 'flexible';
  late ListingLocationSelection? selectedLocation = widget
          .listing?.locationDetails ??
      (widget.listing?.latitude != null && widget.listing?.longitude != null
          ? ListingLocationSelection(
              label: location.text,
              point:
                  LatLng(widget.listing!.latitude!, widget.listing!.longitude!),
              state: widget.listing!.state)
          : null);

  late final deposit = TextEditingController(
    text: widget.listing?.securityDeposit.toStringAsFixed(2) ?? '0',
  );
  late final deliveryFee = TextEditingController(
      text:
          ((widget.listing?.deliveryPricing?['baseFee'] as num?)?.toDouble() ??
                  widget.listing?.deliveryFee ??
                  0)
              .toStringAsFixed(2));
  late bool offerDelivery =
      widget.listing?.fulfilmentMethods.contains('owner_delivery') ?? false;
  late String deliveryMode =
      widget.listing?.deliveryPricing?['mode'] as String? ??
          (widget.listing == null ? 'distance' : 'fixed');
  late final deliveryPerKm = TextEditingController(
      text: ((widget.listing?.deliveryPricing?['perKm'] as num?) ?? 0)
          .toStringAsFixed(2));
  late double? deliveryMaxKm =
      (widget.listing?.deliveryPricing?['maxDistanceKm'] as num?)?.toDouble();
  late bool damageWaiverAvailable =
      widget.listing?.damageWaiverAvailable ?? false;
  late final damageWaiverFee = TextEditingController(
      text: widget.listing?.damageWaiverFee.toStringAsFixed(2) ?? '0');
  late final duration = TextEditingController(
    text: widget.listing?.serviceDurationMinutes?.toString() ??
        (widget.listing?.status == 'draft' ? '' : '60'),
  );
  late final brand = TextEditingController(text: widget.listing?.brand);
  late final productModel =
      TextEditingController(text: widget.listing?.productModel);
  late final isbn = TextEditingController(text: widget.listing?.isbn);
  late final edition = TextEditingController(text: widget.listing?.edition);
  late final variant = TextEditingController(text: widget.listing?.variant);
  late String packageType = widget.listing?.packageType ?? '';
  late final itemAge = TextEditingController(
    text: widget.listing?.itemAgeYears?.toString() ??
        (widget.listing?.status == 'draft' ? '' : '1'),
  );
  final expectedRentalDays = TextEditingController(text: '1');
  List<double> get _itemAgeOptions {
    final existing = widget.listing?.itemAgeYears;
    return <double>{
      for (var years = 0; years <= 100; years++) years.toDouble(),
      for (var years = 0; years < 10; years++) years + 0.5,
      if (existing != null && existing >= 0 && existing <= 100) existing,
    }.toList()
      ..sort();
  }

  String _itemAgeLabel(double years) => years == 0
      ? 'New (0 years)'
      : years == 0.5
          ? '6 months'
          : '${years == years.roundToDouble() ? years.toInt() : years} ${years == 1 ? 'year' : 'years'}';
  String category = RentHubCategories.devices;
  String subcategory = 'Smartphones';
  String requiredLicenceClass = '';
  String condition = 'Excellent';
  final conditionFieldKey = GlobalKey<FormFieldState<String>>();
  bool saving = false;
  String saveProgress = 'Saving listing…';
  bool addingImages = false;
  bool checkingIdentity = false;
  late String? savedListingId = widget.listing?.id;
  bool suggestingPrice = false;
  bool validatingPricing = false;
  bool manualBrand = false;
  bool manualModel = false;
  String? catalogBrandId;
  String? canonicalProductId;
  String? catalogSource;
  String? selectedSuggestionSource;
  String selectedCatalogMatchType = 'manual_entry';
  Map<String, dynamic>? priceRecommendation;
  late final priceOrigin =
      PriceOriginDraft(origin: widget.listing?.priceOrigin ?? 'unknown');
  late final List<String> images;
  late String? vehicleGrantRef = widget.listing?.vehicleGrantRef;
  bool addingGrant = false;
  bool get needsGrant =>
      !widget.isService &&
      category == 'Vehicles' &&
      ['cars', 'motorcycles'].contains(subcategory.trim().toLowerCase());
  Future<void> pickGrant() async {
    if (addingGrant || saving) return;
    final controller = context.read<LiveRentHubController>(),
        account = context.read<LiveRentHubController>().accountGeneration;
    setState(() => addingGrant = true);
    try {
      final photos =
          await pickListingPhotos(context, 1, purpose: 'vehicle_grant');
      if (mounted &&
          controller.accountGeneration == account &&
          photos.isNotEmpty) {
        setState(() => vehicleGrantRef = photos.single);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(error))));
      }
    } finally {
      if (mounted) setState(() => addingGrant = false);
    }
  }

  static const subcategories = <String, List<String>>{
    RentHubCategories.devices: [
      'Smartphones',
      'Cameras',
      'Computers',
      'Audio',
      'Gaming',
      'Other devices',
    ],
    RentHubCategories.vehicles: [
      'Cars',
      'Motorcycles',
      'Bicycles',
      'Other vehicles',
    ],
    RentHubCategories.equipment: [
      'Event equipment',
      'Tools',
      'Sports equipment',
      'Other equipment',
    ],
    RentHubCategories.clothing: [
      'Formal wear',
      'Costumes',
      'Traditional wear',
      'Other clothing',
    ],
    RentHubCategories.books: [
      'Textbooks',
      'Reference books',
      'Fiction',
      'Other books',
    ],
  };

  void _clearPriceRecommendation() {
    if (priceRecommendation != null) {
      setState(() => priceRecommendation = null);
    }
  }

  String get _pricingInputSnapshot => [
        category,
        subcategory,
        condition,
        brand.text,
        productModel.text,
        isbn.text,
        edition.text,
        variant.text,
        packageType,
        itemAge.text,
        expectedRentalDays.text,
        location.text,
        canonicalProductId,
        catalogBrandId,
        _productMatchType,
      ]
          .map((value) => '${value?.toString().length ?? 0}:${value ?? ''}')
          .join('|');

  String get _productMatchType {
    if (canonicalProductId != null) return selectedCatalogMatchType;
    if (catalogBrandId != null) return 'catalog_brand_match_model_manual';
    return 'manual_entry';
  }

  void _clearComparisonDetails() {
    isbn.clear();
    edition.clear();
    variant.clear();
    packageType = '';
  }

  Widget _comparisonDetails() => ExpansionTile(
        maintainState: true,
        tilePadding: EdgeInsets.zero,
        title: RentHubSectionHeader('Product details for price comparisons',
            help:
                'Optional: help avoid comparing different versions or packages.',
            style: Theme.of(context).textTheme.titleMedium),
        children: [
          if (category == RentHubCategories.books) ...[
            const SizedBox(height: 16),
            TextFormField(
                controller: isbn,
                maxLength: 32,
                decoration: const InputDecoration(
                    labelText: 'ISBN (optional)',
                    helperText:
                        'Printed near the barcode. Leave empty if unknown.',
                    helperMaxLines: 3,
                    errorMaxLines: 3),
                validator: validateOptionalIsbn,
                onChanged: (_) => _clearPriceRecommendation(),
                autovalidateMode: AutovalidateMode.onUserInteraction),
            const SizedBox(height: 12),
            TextFormField(
                controller: edition,
                maxLength: 80,
                decoration: const InputDecoration(
                    labelText: 'Edition (optional)',
                    hintText: 'For example, 2nd edition',
                    errorMaxLines: 3),
                validator:
                    const InputRule('Edition', optional: true, maxLength: 80)
                        .validate,
                onChanged: (_) => _clearPriceRecommendation()),
          ] else ...[
            const SizedBox(height: 16),
            TextFormField(
                controller: variant,
                maxLength: 80,
                decoration: const InputDecoration(
                    labelText: 'Version or capacity (optional)',
                    hintText: 'For example, 256GB',
                    errorMaxLines: 3),
                validator: const InputRule('Version or capacity',
                        optional: true, maxLength: 80)
                    .validate,
                onChanged: (_) => _clearPriceRecommendation()),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
                initialValue: packageType,
                key: ValueKey(
                    'price-package-$category-$subcategory-${brand.text}-${productModel.text}-$packageType'),
                isExpanded: true,
                decoration:
                    const InputDecoration(labelText: 'What is included?'),
                items: [
                  const DropdownMenuItem(
                      value: '', child: Text('Not specified')),
                  const DropdownMenuItem(
                      value: 'item_only', child: Text('Item only')),
                  const DropdownMenuItem(
                      value: 'equipment_set', child: Text('Equipment set')),
                  if (subcategory == 'Cameras' || packageType == 'body_only')
                    const DropdownMenuItem(
                        value: 'body_only', child: Text('Camera body only')),
                  if (subcategory == 'Cameras' || packageType == 'with_lens')
                    const DropdownMenuItem(
                        value: 'with_lens', child: Text('Camera with lens')),
                ],
                onChanged: (value) => setState(() {
                      packageType = value ?? '';
                      priceRecommendation = null;
                    })),
          ],
          const SizedBox(height: 16),
        ],
      );

  void _clearCatalogIdentity() {
    selectedSuggestionSource = null;
    _clearComparisonDetails();
    brand.clear();
    productModel.clear();
    catalogBrandId = null;
    canonicalProductId = null;
    catalogSource = null;
    selectedCatalogMatchType = 'manual_entry';
    manualBrand = false;
    manualModel = false;
  }

  void _manualBrandChanged(String value) {
    setState(() {
      selectedSuggestionSource = null;
      _clearComparisonDetails();
      priceRecommendation = null;
      catalogBrandId = null;
      canonicalProductId = null;
      catalogSource = null;
      selectedCatalogMatchType = 'manual_entry';
    });
  }

  void _manualModelChanged(String value) {
    setState(() {
      selectedSuggestionSource = null;
      _clearComparisonDetails();
      priceRecommendation = null;
      canonicalProductId = null;
      selectedCatalogMatchType = 'manual_entry';
    });
  }

  void _toggleManualBrand() {
    setState(() {
      selectedSuggestionSource = null;
      manualBrand = !manualBrand;
      manualModel = manualBrand;
      catalogBrandId = null;
      canonicalProductId = null;
      catalogSource = null;
      selectedCatalogMatchType = 'manual_entry';
      priceRecommendation = null;
    });
  }

  void _toggleManualModel() {
    setState(() {
      selectedSuggestionSource = null;
      manualModel = !manualModel;
      canonicalProductId = null;
      selectedCatalogMatchType = 'manual_entry';
      priceRecommendation = null;
    });
  }

  Future<void> _pickBrand() async {
    final requestedCategory = category, requestedSubcategory = subcategory;
    final controller = context.read<LiveRentHubController>();
    final requestedAccount = controller.profile?.id;
    final result = await showCatalogPicker(
      context,
      title: category == RentHubCategories.books
          ? 'Choose an author or publisher'
          : 'Choose a brand',
      labelKey: 'brand',
      currentValue: brand.text,
      loadPage: (query,
              {required limit, required refresh, required preferCache}) =>
          controller.loadCatalogPage(
              category: requestedCategory,
              subcategory: requestedSubcategory,
              query: query,
              mode: 'evidence',
              limit: limit,
              refresh: refresh,
              preferCache: preferCache),
      findMorePage: (query,
              {required limit, required refresh, required preferCache}) =>
          controller.loadCatalogPage(
              category: requestedCategory,
              subcategory: requestedSubcategory,
              query: query,
              limit: limit,
              refresh: refresh,
              preferCache: preferCache),
    );
    if (!mounted ||
        result == null ||
        controller.profile?.id != requestedAccount ||
        category != requestedCategory ||
        subcategory != requestedSubcategory) {
      return;
    }
    if (result['_manual'] == true) {
      if (!manualBrand) _toggleManualBrand();
      return;
    }
    setState(() {
      final changed = brand.text != result['brand'] ||
          catalogBrandId != result['catalogBrandId'];
      brand.text = result['brand'] as String? ?? '';
      catalogBrandId = result['catalogBrandId'] as String?;
      catalogSource = result['catalogSource'] as String?;
      manualBrand = false;
      manualModel = false;
      if (changed) {
        selectedSuggestionSource = null;
        _clearComparisonDetails();
        productModel.clear();
        canonicalProductId = null;
      }
      priceRecommendation = null;
    });
    // The model picker loads its first page on opening, without a search term.
    if (productModel.text.isEmpty) {
      await _pickModel();
    }
  }

  Future<void> _pickModel() async {
    final requestedCategory = category, requestedSubcategory = subcategory;
    final requestedBrand = brand.text, requestedId = catalogBrandId;
    if (requestedBrand.trim().isEmpty) return;
    final controller = context.read<LiveRentHubController>();
    final requestedAccount = controller.profile?.id;
    final result = await showCatalogPicker(
      context,
      title: category == RentHubCategories.books
          ? 'Choose a title or edition'
          : 'Choose a model',
      labelKey: 'model',
      currentValue: productModel.text,
      loadPage: (query,
              {required limit, required refresh, required preferCache}) =>
          controller.loadCatalogPage(
              category: requestedCategory,
              subcategory: requestedSubcategory,
              brand: requestedBrand,
              catalogBrandId: requestedId,
              query: query,
              mode: 'evidence',
              limit: limit,
              refresh: refresh,
              preferCache: preferCache),
      findMorePage: (query,
              {required limit, required refresh, required preferCache}) =>
          controller.loadCatalogPage(
              category: requestedCategory,
              subcategory: requestedSubcategory,
              brand: requestedBrand,
              catalogBrandId: requestedId,
              query: query,
              limit: limit,
              refresh: refresh,
              preferCache: preferCache),
    );
    if (!mounted ||
        result == null ||
        controller.profile?.id != requestedAccount ||
        category != requestedCategory ||
        subcategory != requestedSubcategory ||
        catalogBrandId != requestedId ||
        brand.text != requestedBrand ||
        manualBrand) {
      return;
    }
    if (result['_manual'] == true) {
      if (!manualModel) _toggleManualModel();
      return;
    }
    setState(() {
      if (productModel.text != result['model'] ||
          (result['packageType'] is String &&
              (result['packageType'] as String).isNotEmpty &&
              result['packageType'] != packageType)) {
        _clearComparisonDetails();
      }
      productModel.text = result['model'] as String? ?? '';
      canonicalProductId = result['canonicalProductId'] as String?;
      catalogSource = result['catalogSource'] as String?;
      selectedSuggestionSource =
          result['selectionSource'] as String? ?? 'catalogue';
      for (final entry
          in {'variant': variant, 'edition': edition, 'isbn': isbn}.entries) {
        final value = result[entry.key];
        if (value is String && value.isNotEmpty) entry.value.text = value;
      }
      final lens = result['includedLens'];
      if (lens is String && lens.isNotEmpty) variant.text = lens;
      final selectedPackage = result['packageType'];
      if (selectedPackage is String &&
          ['item_only', 'body_only', 'with_lens', 'equipment_set']
              .contains(selectedPackage)) {
        packageType = selectedPackage;
      }
      // Explicitly selecting an entry is an exact selection, not a fuzzy search guess.
      selectedCatalogMatchType = 'exact_catalog_match';
      manualModel = false;
      priceRecommendation = null;
    });
  }

  String _listingState() {
    if (selectedLocation?.state.isNotEmpty == true) {
      return selectedLocation!.state;
    }
    const states = [
      'Kuala Lumpur',
      'Selangor',
      'Johor',
      'Penang',
      'Perak',
      'Negeri Sembilan',
      'Melaka',
      'Pahang',
      'Kedah',
      'Kelantan',
      'Terengganu',
      'Perlis',
      'Sabah',
      'Sarawak',
      'Putrajaya',
      'Labuan',
    ];
    final entered = location.text.toLowerCase();
    return states.firstWhere(
      (state) => entered.contains(state.toLowerCase()),
      orElse: () => '',
    );
  }

  Future<void> _suggestPrice() async {
    final identityError = category == RentHubCategories.books
        ? validateOptionalIsbn(isbn.text)
        : const InputRule('Version or capacity', optional: true, maxLength: 80)
            .validate(variant.text);
    final editionError = category == RentHubCategories.books
        ? const InputRule('Edition', optional: true, maxLength: 80)
            .validate(edition.text)
        : null;
    if (identityError != null || editionError != null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(identityError ?? editionError!)));
      return;
    }
    var valid = true;
    validatingPricing = true;
    for (final key in [
      conditionFieldKey,
      brandFieldKey,
      modelFieldKey,
      ageFieldKey,
      daysFieldKey,
    ]) {
      final field = key.currentState;
      if (field != null && field.widget.enabled && !field.validate()) {
        valid = false;
      }
    }
    validatingPricing = false;
    if (location.text.trim().length < 2 || location.text.length > 240) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Enter a location name (2–240 characters).')));
      valid = false;
    }
    if (!valid) return;
    final age = double.tryParse(itemAge.text);
    final rentalDays = int.tryParse(expectedRentalDays.text);
    if (age == null || age < 0 || age > 100) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid item age from 0 to 100.')),
      );
      return;
    }
    if (rentalDays == null || rentalDays < 1 || rentalDays > 365) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Expected rental duration must be 1 to 365 days.'),
        ),
      );
      return;
    }
    if (brand.text.trim().isEmpty || productModel.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Enter the maker or author and the exact product or edition for a comparable price.',
          ),
        ),
      );
      return;
    }
    final inputSnapshot = _pricingInputSnapshot;
    setState(() => suggestingPrice = true);
    try {
      final suggestion = await context
          .read<LiveRentHubController>()
          .getPriceRecommendation(
            category: category,
            subcategory: subcategory,
            condition: condition,
            brand: brand.text,
            productModel: productModel.text,
            isbn: category == RentHubCategories.books ? isbn.text : '',
            edition: category == RentHubCategories.books ? edition.text : '',
            variant: variant.text,
            packageType: packageType,
            itemAgeYears: age,
            rentalDurationDays: rentalDays,
            state: _listingState(),
            excludeListingId: widget.listing?.id,
            canonicalProductId: canonicalProductId,
            catalogBrandId: catalogBrandId,
            productMatchType: _productMatchType,
            catalogSource: catalogSource,
            location: location.text.trim(),
          );
      if (mounted && inputSnapshot == _pricingInputSnapshot) {
        setState(() => priceRecommendation = suggestion);
      }
    } catch (exception) {
      if (mounted && inputSnapshot == _pricingInputSnapshot) {
        setState(() => priceRecommendation = {'available': false});
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => suggestingPrice = false);
    }
  }

  Future<void> _addImage() async {
    if (images.length >= 10 || saving || addingImages) return;
    final controller = context.read<LiveRentHubController>();
    final account = controller.profile?.id;
    setState(() => addingImages = true);
    try {
      final references = await pickListingPhotos(context, 10 - images.length);
      if (mounted && account == controller.profile?.id) {
        setState(() {
          images.addAll(references);
        });
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => addingImages = false);
    }
  }

  Future<void> _removeImage(int index) async {
    final reference = images[index];
    try {
      await context.read<LiveRentHubController>().deleteUpload(reference);
      if (mounted) {
        setState(() {
          images.remove(reference);
        });
      }
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    }
  }

  @override
  void initState() {
    super.initState();
    images = [...?widget.listing?.images];
    price.addListener(_priceEdited);
    catalogBrandId = widget.listing?.catalogBrandId.isEmpty == false
        ? widget.listing!.catalogBrandId
        : null;
    canonicalProductId = widget.listing?.canonicalProductId.isEmpty == false
        ? widget.listing!.canonicalProductId
        : null;
    catalogSource = widget.listing?.catalogSource.isEmpty == false
        ? widget.listing!.catalogSource
        : null;
    selectedCatalogMatchType =
        widget.listing?.productMatchType ?? 'manual_entry';
    // New listings start in catalogue-search mode. Existing manual listings
    // stay editable as manual data until their owner opts into catalogue search.
    manualBrand =
        widget.listing != null && selectedCatalogMatchType == 'manual_entry';
    manualModel = widget.listing != null &&
        (selectedCatalogMatchType == 'manual_entry' ||
            selectedCatalogMatchType == 'catalog_brand_match_model_manual');
    if (widget.isService) {
      category = RentHubCategories.services;
    } else if (widget.listing != null) {
      category = widget.listing!.category;
      requiredLicenceClass = widget.listing!.requiredLicenceClass;
      final savedSubcategory = widget.listing!.subcategory;
      if (subcategories[category]?.contains(savedSubcategory) ?? false) {
        subcategory = savedSubcategory;
      } else {
        subcategory = subcategories[category]!.first;
      }
      condition = widget.listing!.condition;
    }
  }

  @override
  void dispose() {
    title.dispose();
    description.dispose();
    price.dispose();
    priceFocus.dispose();
    location.dispose();
    deposit.dispose();
    deliveryFee.dispose();
    deliveryPerKm.dispose();
    damageWaiverFee.dispose();
    duration.dispose();
    brand.dispose();
    productModel.dispose();
    isbn.dispose();
    edition.dispose();
    variant.dispose();
    itemAge.dispose();
    expectedRentalDays.dispose();
    super.dispose();
  }

  void _priceEdited() => priceOrigin.edited();

  String? _draftError() {
    // Empty fields are deliberately allowed; supplied values still keep their
    // format/range limits. Never parse a malformed numeric value as zero.
    final fields = <(TextEditingController, InputRule)>[
      (
        title,
        const InputRule('Title', optional: true, minLength: 0, maxLength: 120)
      ),
      (description, InputRules.description),
      (
        price,
        !widget.isService && category == RentHubCategories.books
            ? InputRules.bookPriceRm
            : InputRules.priceRm
      ),
      if (!(widget.isService && venueMode == 'online'))
        (
          location,
          InputRule('Location', maxLength: selectedLocation == null ? 160 : 240)
        ),
      if (widget.isService) (duration, InputRules.durationMinutes),
      if (!widget.isService) ...[
        (brand, InputRules.brandMaker),
        (productModel, InputRules.productModel),
        (itemAge, InputRules.itemAgeYears),
        (expectedRentalDays, InputRules.typicalRentalDays),
        (deposit, InputRules.securityDepositRm),
        if (damageWaiverAvailable)
          (damageWaiverFee, InputRules.damageWaiverFeeRm),
        (
          deliveryFee,
          const InputRule('Delivery fee',
              kind: InputKind.money, max: 100000, maxLength: 30)
        ),
        if (offerDelivery && deliveryMode == 'distance')
          (
            deliveryPerKm,
            const InputRule('Fee per kilometre',
                kind: InputKind.money, max: 100000, maxLength: 30)
          ),
        (edition, const InputRule('Edition', optional: true, maxLength: 80)),
        (
          variant,
          const InputRule('Version or capacity', optional: true, maxLength: 80)
        ),
      ],
    ];
    for (final (controller, rule) in fields) {
      if (controller.text.trim().isEmpty) continue;
      final error = rule.validate(controller.text);
      if (error != null) return error;
    }
    return !widget.isService && category == RentHubCategories.books
        ? validateOptionalIsbn(isbn.text)
        : null;
  }

  Future<void> _save({bool submitForReview = true}) async {
    if (saving || checkingIdentity || addingImages || addingGrant) return;
    if (!submitForReview && widget.listing?.status == 'active') return;
    if (submitForReview) {
      if (!InputValidation.validate(context) ||
          !formKey.currentState!.validate()) {
        return;
      }
    } else {
      final error = _draftError();
      if (error != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error)));
        return;
      }
    }
    if (submitForReview) {
      if (needsGrant && vehicleGrantRef == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Add the vehicle registration document before submitting.')));
        return;
      }
      FocusManager.instance.primaryFocus?.unfocus();
      setState(() => checkingIdentity = true);
      final approved = await ensureMarketplaceIdentity(context,
          action: 'submit or publish a listing');
      if (!mounted) return;
      setState(() => checkingIdentity = false);
      if (!approved) return;
    }
    if (submitForReview && !widget.isService && images.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Upload at least three item images for verification.'),
        ),
      );
      return;
    }
    final locationUnchanged = widget.listing != null &&
        location.text ==
            (widget.listing!.locationDetails?.label ??
                widget.listing!.location);
    if (submitForReview &&
        !(widget.isService && venueMode == 'online') &&
        selectedLocation == null &&
        !locationUnchanged) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Choose and confirm a map pin for the location.')));
      return;
    }
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      saving = true;
      saveProgress = submitForReview ? 'Saving listing…' : 'Saving draft…';
    });
    final area = [selectedLocation?.city ?? '', selectedLocation?.state ?? '']
        .where((text) => text.isNotEmpty)
        .join(', ');
    final payload = <String, dynamic>{
      'title': title.text.trim(),
      'description': description.text.trim(),
      'category': category,
      'vehicleGrantRef': needsGrant ? vehicleGrantRef : null,
      'listingType': widget.isService ? 'service' : 'physical',
      'dailyPrice': price.text.trim().isEmpty ? null : double.parse(price.text),
      if (!widget.isService) 'priceProvenance': priceOrigin.toJson(),
      'location': widget.isService && venueMode == 'online'
          ? 'Online'
          : selectedLocation == null
              ? location.text.trim()
              : area.isEmpty
                  ? 'Pinned location'
                  : area.length <= 160
                      ? area
                      : selectedLocation!.city,
      if (selectedLocation != null)
        'coordinates': selectedLocation!.coordinates,
      if (selectedLocation != null)
        'locationDetails':
            selectedLocation!.copyWith(label: location.text.trim()).toJson(),
      'state': _listingState(),
      if (images.isNotEmpty) 'images': images,
      if (widget.isService) ...{
        'priceUnit': 'package',
        'serviceDetails': {
          'packageName': title.text.trim(),
          if (duration.text.trim().isNotEmpty)
            'durationMinutes': int.parse(duration.text),
          'venueMode': venueMode,
          'inclusions': ['Service package as described'],
        },
      } else ...{
        'subcategory': subcategory,
        'requiredLicenceClass':
            category == RentHubCategories.vehicles ? requiredLicenceClass : '',
        'brand': brand.text.trim(),
        'productModel': productModel.text.trim(),
        'isbn': category == RentHubCategories.books ? isbn.text.trim() : '',
        'edition':
            category == RentHubCategories.books ? edition.text.trim() : '',
        'variant': variant.text.trim(),
        'packageType': packageType,
        'canonicalProductId': canonicalProductId,
        'catalogBrandId': catalogBrandId,
        'productMatchType': _productMatchType,
        'catalogSource': catalogSource,
        'itemAgeYears':
            itemAge.text.trim().isEmpty ? null : double.parse(itemAge.text),
        'priceUnit': 'day',
        if (condition.isNotEmpty) 'condition': condition,
        if (deposit.text.trim().isNotEmpty)
          'securityDeposit': double.parse(deposit.text),
        'deliveryFee': offerDelivery &&
                deliveryMode == 'fixed' &&
                deliveryFee.text.trim().isNotEmpty
            ? double.parse(deliveryFee.text)
            : 0,
        'deliveryPricing': offerDelivery && deliveryMode == 'distance'
            ? {
                'mode': 'distance',
                'scope': 'dropoff_only',
                if (deliveryFee.text.trim().isNotEmpty)
                  'baseFee': double.parse(deliveryFee.text),
                if (deliveryPerKm.text.trim().isNotEmpty)
                  'perKm': double.parse(deliveryPerKm.text),
                if (deliveryMaxKm != null) 'maxDistanceKm': deliveryMaxKm,
              }
            : null,
        'damageWaiverAvailable': damageWaiverAvailable,
        'damageWaiverFee':
            damageWaiverAvailable && damageWaiverFee.text.trim().isNotEmpty
                ? double.parse(damageWaiverFee.text)
                : 0,
        'fulfilmentMethods': ['pickup', if (offerDelivery) 'owner_delivery'],
      },
    };
    try {
      final controller = context.read<LiveRentHubController>();
      if (savedListingId == null) {
        final draft = await controller.createOwnerListing(payload,
            submitForReview: false);
        savedListingId = draft.id;
      } else {
        await controller.updateOwnerListing(savedListingId!, payload,
            submitForReview: false);
      }
      if (submitForReview) {
        if (!mounted) return;
        setState(() => saveProgress = 'Submitting for review…');
        await controller.submitOwnerListing(savedListingId!);
      }
      if (!mounted) return;
      setState(() => saving = false);
      showMockSuccess(
        context,
        !submitForReview
            ? 'Draft saved. Submit when ready; MyKad approval is required.'
            : widget.listing == null
                ? 'Listing submitted for moderation'
                : 'Changes submitted for moderation',
      );
      Navigator.pop(context);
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
  Widget build(BuildContext context) => BlockingProgress(
      busy: saving || checkingIdentity,
      label: checkingIdentity ? 'Checking verification…' : saveProgress,
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.listing == null
                ? (widget.isService ? 'Create Service' : 'Create Item')
                : 'Edit Listing',
          ),
        ),
        body: SafeArea(
          child: Center(
            child: SizedBox(
              width: 680,
              child: Form(
                key: formKey,
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const ListingSectionHeading('Details'),
                      TextFormField(
                        controller: title,
                        decoration: (const InputDecoration(labelText: 'Title'))
                            .copyWith(counterText: '', errorMaxLines: 3),
                        validator: InputValidation.compose(
                            InputRules.title.validate,
                            (value) => (value?.trim().length ?? 0) >= 3
                                ? null
                                : 'Enter at least 3 characters'),
                        inputFormatters:
                            InputValidation.formatters(InputRules.title, title),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        maxLength: InputRules.title.maxLength,
                        maxLengthEnforcement: InputValidation.lengthEnforcement,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: description,
                        maxLines: 4,
                        decoration:
                            (const InputDecoration(labelText: 'Description'))
                                .copyWith(counterText: '', errorMaxLines: 3),
                        validator: InputRules.description.validate,
                        inputFormatters: InputValidation.formatters(
                            InputRules.description, description),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        maxLength: InputRules.description.maxLength,
                        maxLengthEnforcement: InputValidation.lengthEnforcement,
                      ),
                      const SizedBox(height: 12),
                      const ListingSectionHeading('Photos'),
                      if (needsGrant)
                        MarketplaceSection(
                            child: Padding(
                                padding: const EdgeInsets.all(16),
                                child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.stretch,
                                    children: [
                                      Text('Vehicle registration document',
                                          style: Theme.of(context)
                                              .textTheme
                                              .titleMedium),
                                      const Text('Private · Admin review'),
                                      if (vehicleGrantRef != null)
                                        PhotoAttachmentTile(
                                            reference: vehicleGrantRef!,
                                            label:
                                                'Vehicle registration document',
                                            onRemove: saving || addingGrant
                                                ? null
                                                : () => setState(() =>
                                                    vehicleGrantRef = null)),
                                      OutlinedButton.icon(
                                          onPressed: saving || addingGrant
                                              ? null
                                              : pickGrant,
                                          icon: const Icon(
                                              Icons.upload_file_outlined),
                                          label: Text(addingGrant
                                              ? 'Adding document...'
                                              : vehicleGrantRef == null
                                                  ? 'Add registration photo'
                                                  : 'Replace registration photo')),
                                    ]))),
                      MarketplaceSection(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  const Expanded(
                                    child: Text(
                                      'Listing images',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  Text('${images.length}/10'),
                                  IconButton(
                                    tooltip: 'Add photos',
                                    onPressed: saving ||
                                            addingImages ||
                                            images.length >= 10
                                        ? null
                                        : _addImage,
                                    icon: const Icon(
                                        Icons.add_photo_alternate_outlined),
                                  ),
                                ],
                              ),
                              Text(
                                  widget.isService
                                      ? 'JPEG, PNG, WebP · Max 10 MB'
                                      : '3–10 photos · JPEG, PNG, WebP · Max 10 MB',
                                  style: const TextStyle(
                                      color: AppColors.secondaryText)),
                              for (var index = 0;
                                  index < images.length;
                                  index++)
                                PhotoAttachmentTile(
                                    reference: images[index],
                                    label: 'Image ${index + 1}',
                                    onOpen: () => Navigator.push<void>(
                                        context,
                                        MaterialPageRoute(
                                            builder: (_) => ListingPhotoViewer(
                                                photos:
                                                    List<String>.unmodifiable(
                                                        images),
                                                title: title.text.trim().isEmpty
                                                    ? 'Listing photos'
                                                    : title.text.trim(),
                                                initialIndex: index))),
                                    onRemove: saving || addingImages
                                        ? null
                                        : () => _removeImage(index)),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      if (!widget.isService)
                        const ListingSectionHeading('Product'),
                      if (!widget.isService)
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          initialValue: category,
                          decoration:
                              const InputDecoration(labelText: 'Category'),
                          items: const [
                            RentHubCategories.devices,
                            RentHubCategories.vehicles,
                            RentHubCategories.equipment,
                            RentHubCategories.clothing,
                            RentHubCategories.books,
                          ]
                              .map((value) => DropdownMenuItem(
                                  value: value, child: Text(value)))
                              .toList(),
                          onChanged: (value) => setState(() {
                            category = value!;
                            subcategory = subcategories[category]!.first;
                            priceRecommendation = null;
                            _clearCatalogIdentity();
                          }),
                        ),
                      if (!widget.isService) const SizedBox(height: 12),
                      if (!widget.isService) ...[
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          key: ValueKey(category),
                          initialValue: subcategory,
                          decoration: const InputDecoration(
                            labelText: 'Specific category',
                          ),
                          items: subcategories[category]!
                              .map(
                                (value) => DropdownMenuItem(
                                  value: value,
                                  child: Text(value),
                                ),
                              )
                              .toList(),
                          onChanged: (value) => setState(() {
                            subcategory = value!;
                            priceRecommendation = null;
                            _clearCatalogIdentity();
                          }),
                        ),
                        const SizedBox(height: 12),
                        if (category == RentHubCategories.vehicles) ...[
                          DropdownButtonFormField<String>(
                            initialValue: requiredLicenceClass,
                            isExpanded: true,
                            decoration: const InputDecoration(
                                labelText: 'Required driving licence class',
                                helperText:
                                    'Choose the class suitable for this vehicle. The renter’s licence will be reviewed.'),
                            items: [
                              '',
                              'A',
                              'A1',
                              'B',
                              'B1',
                              'B2',
                              'C',
                              'D',
                              'DA',
                              'E',
                              'E1',
                              'E2',
                              'F',
                              'G',
                              'H',
                              'I'
                            ]
                                .map((value) => DropdownMenuItem(
                                    value: value,
                                    child: Text(
                                        value.isEmpty
                                            ? 'Licence class to be reviewed'
                                            : value,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: (value) => setState(
                                () => requiredLicenceClass = value ?? ''),
                          ),
                          const SizedBox(height: 12),
                        ],
                        DropdownButtonFormField<String>(
                          isExpanded: true,
                          key: conditionFieldKey,
                          initialValue: condition.isEmpty ? null : condition,
                          hint: const Text('Choose condition'),
                          validator: (value) => value == null || value.isEmpty
                              ? 'Choose the item condition'
                              : null,
                          decoration:
                              const InputDecoration(labelText: 'Condition'),
                          items: const [
                            'Fair',
                            'Good',
                            'Very good',
                            'Excellent',
                            'Like New'
                          ]
                              .map((value) => DropdownMenuItem(
                                  value: value, child: Text(value)))
                              .toList(),
                          onChanged: (value) => setState(() {
                            condition = value!;
                            priceRecommendation = null;
                          }),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: brand,
                          key: brandFieldKey,
                          readOnly: !manualBrand,
                          onTap: manualBrand ? null : _pickBrand,
                          onChanged: _manualBrandChanged,
                          decoration: (InputDecoration(
                            labelText: category == RentHubCategories.books
                                ? 'Author / publisher'
                                : 'Brand / maker',
                            hintText: category == RentHubCategories.books
                                ? 'For example, J.R.R. Tolkien'
                                : 'For example, Apple, Sony or Canon',
                            suffixIcon: Icon(manualBrand
                                ? Icons.edit_outlined
                                : Icons.expand_more),
                          )).copyWith(counterText: '', errorMaxLines: 3),
                          validator: (value) => validatingPricing &&
                                  (value?.trim().isEmpty ?? true)
                              ? 'Enter a brand or author before requesting a price'
                              : InputRules.brandMaker.validate(value),
                          inputFormatters: InputValidation.formatters(
                              InputRules.brandMaker, brand),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          maxLength: InputRules.brandMaker.maxLength,
                          maxLengthEnforcement:
                              InputValidation.lengthEnforcement,
                        ),
                        Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton(
                                onPressed: _toggleManualBrand,
                                child: Text(manualBrand
                                    ? 'Choose from the catalogue'
                                    : 'Enter brand manually'))),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: productModel,
                          key: modelFieldKey,
                          enabled: brand.text.trim().isNotEmpty,
                          readOnly: !manualModel && !manualBrand,
                          onTap: manualModel || manualBrand ? null : _pickModel,
                          onChanged: _manualModelChanged,
                          decoration: (InputDecoration(
                            labelText: category == RentHubCategories.books
                                ? 'Title / edition'
                                : 'Model',
                            suffixIcon: Icon(manualModel || manualBrand
                                ? Icons.edit_outlined
                                : Icons.expand_more),
                            hintText: category == RentHubCategories.books
                                ? 'For example, The Lord of the Rings Trilogy'
                                : 'For example, iPhone 15 Pro Max 256GB',
                          )).copyWith(counterText: '', errorMaxLines: 3),
                          validator: (value) => validatingPricing &&
                                  (value?.trim().isEmpty ?? true)
                              ? 'Enter the exact product before requesting a price'
                              : InputRules.productModel.validate(value),
                          inputFormatters: InputValidation.formatters(
                              InputRules.productModel, productModel),
                          autovalidateMode: AutovalidateMode.onUserInteraction,
                          maxLength: InputRules.productModel.maxLength,
                          maxLengthEnforcement:
                              InputValidation.lengthEnforcement,
                        ),
                        _comparisonDetails(),
                        if (brand.text.trim().isNotEmpty && !manualBrand)
                          Align(
                              alignment: Alignment.centerLeft,
                              child: TextButton(
                                  onPressed: _toggleManualModel,
                                  child: Text(manualModel
                                      ? 'Choose from the catalogue'
                                      : 'Enter model manually'))),
                        ListingFieldPair(
                          first: DropdownButtonFormField<String>(
                            key: ageFieldKey,
                            initialValue:
                                double.tryParse(itemAge.text)?.toString(),
                            isExpanded: true,
                            menuMaxHeight: 320,
                            hint: const Text('Select item age'),
                            items: [
                              for (final age in _itemAgeOptions)
                                DropdownMenuItem(
                                    value: age.toString(),
                                    child: Text(_itemAgeLabel(age))),
                            ],
                            onChanged: saving
                                ? null
                                : (value) => setState(() {
                                      itemAge.text = value ?? '';
                                      priceRecommendation = null;
                                    }),
                            decoration: (const InputDecoration(
                              labelText: 'Item age (years)',
                            )).copyWith(counterText: '', errorMaxLines: 3),
                            validator: InputValidation.compose(
                                InputRules.itemAgeYears.validate, (value) {
                              final parsed = double.tryParse(value ?? '');
                              return parsed != null &&
                                      parsed >= 0 &&
                                      parsed <= 100
                                  ? null
                                  : 'Use 0 to 100';
                            }),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                          ),
                          second: DropdownButtonFormField<String>(
                            key: daysFieldKey,
                            initialValue: expectedRentalDays.text,
                            isExpanded: true,
                            menuMaxHeight: 320,
                            items: [
                              for (var days = 1; days <= 365; days++)
                                DropdownMenuItem(
                                    value: '$days',
                                    child: Text(
                                        '$days ${days == 1 ? 'day' : 'days'}')),
                            ],
                            onChanged: saving
                                ? null
                                : (value) => setState(() {
                                      expectedRentalDays.text = value ?? '';
                                      priceRecommendation = null;
                                    }),
                            decoration: (const InputDecoration(
                              labelText: 'Expected rental length (days)',
                            )).copyWith(counterText: '', errorMaxLines: 3),
                            validator: InputValidation.compose(
                                InputRules.typicalRentalDays.validate, (value) {
                              final parsed = int.tryParse(value ?? '');
                              return parsed != null &&
                                      parsed >= 1 &&
                                      parsed <= 365
                                  ? null
                                  : 'Use 1 to 365';
                            }),
                            autovalidateMode:
                                AutovalidateMode.onUserInteraction,
                          ),
                        ),
                        const SizedBox(height: 12),
                      ],
                      const ListingSectionHeading('Pricing'),
                      TextFormField(
                        controller: price,
                        focusNode: priceFocus,
                        onChanged: (_) => _clearPriceRecommendation(),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        decoration: (InputDecoration(
                          labelText: widget.isService
                              ? 'Package price (RM)'
                              : 'Daily price (RM)',
                        )).copyWith(counterText: '', errorMaxLines: 3),
                        validator: InputValidation.compose(
                            (!widget.isService &&
                                        category == RentHubCategories.books
                                    ? InputRules.bookPriceRm
                                    : InputRules.priceRm)
                                .validate,
                            (value) => (double.tryParse(value ?? '') ?? 0) > 0
                                ? null
                                : 'Enter a valid price'),
                        inputFormatters: InputValidation.formatters(
                            InputRules.priceRm, price),
                        autovalidateMode: AutovalidateMode.onUserInteraction,
                        maxLength: InputRules.priceRm.maxLength,
                        maxLengthEnforcement: InputValidation.lengthEnforcement,
                      ),
                      if (!widget.isService) ...[
                        const SizedBox(height: 8),
                        OutlinedButton.icon(
                          onPressed: suggestingPrice ? null : _suggestPrice,
                          icon: const Icon(Icons.auto_awesome_outlined),
                          label: Text(suggestingPrice
                              ? 'Finding a price…'
                              : 'Suggest a daily price'),
                        ),
                        if (priceRecommendation != null) ...[
                          const SizedBox(height: 8),
                          LivePriceSuggestion(
                            suggestion:
                                PriceSuggestionView(priceRecommendation!),
                            onRetry: suggestingPrice ? null : _suggestPrice,
                            onManual: priceFocus.requestFocus,
                            onUse: () => setState(() {
                              price.text =
                                  PriceSuggestionView(priceRecommendation!)
                                      .amount!
                                      .toStringAsFixed(2);
                              priceOrigin.useSuggestion(
                                  PriceSuggestionView(priceRecommendation!)
                                      .amount!
                                      .toDouble(),
                                  priceRecommendation!['model_version']
                                      as String?);
                              priceRecommendation = null;
                            }),
                          ),
                        ],
                      ],
                      const SizedBox(height: 12),
                      if (!widget.isService) ...[
                        ListingValuePicker(
                            controller: deposit,
                            label: 'Security deposit (RM)',
                            rule: InputRules.securityDepositRm,
                            enabled: !saving),
                      ],
                      if (!widget.isService) ...[
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Offer delivery'),
                            value: offerDelivery,
                            onChanged: saving
                                ? null
                                : (value) =>
                                    setState(() => offerDelivery = value)),
                        if (offerDelivery) ...[
                          DropdownButtonFormField<String>(
                              initialValue: deliveryMode,
                              isExpanded: true,
                              decoration: const InputDecoration(
                                  labelText: 'Delivery pricing'),
                              items: const [
                                DropdownMenuItem(
                                    value: 'fixed', child: Text('Fixed fee')),
                                DropdownMenuItem(
                                    value: 'distance',
                                    child: Text('By road distance'))
                              ],
                              onChanged: saving
                                  ? null
                                  : (value) =>
                                      setState(() => deliveryMode = value!)),
                          const SizedBox(height: 12),
                          ListingValuePicker(
                              controller: deliveryFee,
                              label: deliveryMode == 'fixed'
                                  ? 'Delivery fee (RM)'
                                  : 'Base delivery fee (RM)',
                              rule: const InputRule('Delivery fee',
                                  kind: InputKind.money, max: 100000),
                              enabled: !saving),
                          if (deliveryMode == 'distance') ...[
                            const SizedBox(height: 12),
                            ListingValuePicker(
                                controller: deliveryPerKm,
                                label: 'Additional fee (RM/km)',
                                rule: const InputRule('Fee per kilometre',
                                    kind: InputKind.money, max: 100000),
                                enabled: !saving),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<double>(
                                initialValue: deliveryMaxKm,
                                isExpanded: true,
                                decoration: const InputDecoration(
                                    labelText:
                                        'Maximum delivery distance (km)'),
                                items: ({
                                  ...<double>[
                                    1,
                                    2,
                                    5,
                                    10,
                                    15,
                                    20,
                                    25,
                                    30,
                                    50,
                                    75,
                                    100,
                                    150,
                                    200,
                                    300,
                                    500,
                                    1000
                                  ],
                                  if (deliveryMaxKm != null) deliveryMaxKm!
                                }.toList()
                                      ..sort())
                                    .map((value) => DropdownMenuItem(
                                        value: value, child: Text('$value km')))
                                    .toList(),
                                validator: (value) => value == null
                                    ? 'Choose a delivery range.'
                                    : null,
                                onChanged: saving
                                    ? null
                                    : (value) =>
                                        setState(() => deliveryMaxKm = value)),
                            const SizedBox(height: 8),
                            const Text(
                                'Delivery to renter only. Return arranged separately.'),
                          ],
                        ],
                      ],
                      if (!widget.isService) ...[
                        const SizedBox(height: 12),
                        SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Offer damage waiver'),
                            subtitle: const Text(
                                'Renters can choose it before payment.'),
                            value: damageWaiverAvailable,
                            onChanged: saving
                                ? null
                                : (value) => setState(
                                    () => damageWaiverAvailable = value)),
                        if (damageWaiverAvailable) ...[
                          const SizedBox(height: 12),
                          ListingValuePicker(
                              controller: damageWaiverFee,
                              label: 'Damage-waiver fee (RM)',
                              rule: InputRules.damageWaiverFeeRm,
                              enabled: !saving),
                          const SizedBox(height: 8),
                          const Text(
                              'One fee per booking. Claims need administrator review.'),
                        ],
                      ],
                      const ListingSectionHeading('Location and availability'),
                      if (widget.isService)
                        DropdownButtonFormField<String>(
                            isExpanded: true,
                            initialValue: venueMode,
                            decoration: const InputDecoration(
                                labelText: 'Service location type'),
                            items: const [
                              DropdownMenuItem(
                                  value: 'owner_location',
                                  child: Text('At my location',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                              DropdownMenuItem(
                                  value: 'renter_location',
                                  child: Text('At the renter location',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                              DropdownMenuItem(
                                  value: 'flexible',
                                  child: Text('Chosen when booking',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis)),
                              DropdownMenuItem(
                                  value: 'online', child: Text('Online'))
                            ],
                            onChanged: (value) =>
                                setState(() => venueMode = value!)),
                      if (widget.isService) const SizedBox(height: 20),
                      if (!(widget.isService && venueMode == 'online'))
                        LiveLocationField(
                            mapBuilder: widget.locationMapBuilder,
                            api: ListingLocationApi(
                                context.read<LiveRentHubController>().api),
                            controller: location,
                            value: selectedLocation,
                            enabled: !saving,
                            requirePin: widget.listing == null ||
                                location.text !=
                                    (widget.listing!.locationDetails?.label ??
                                        widget.listing!.location),
                            onChanged: (value) {
                              setState(() => selectedLocation = value);
                              _clearPriceRecommendation();
                            }),
                      const SizedBox(height: 20),
                      if (widget.isService)
                        ListingValuePicker(
                            controller: duration,
                            label: 'Service duration',
                            rule: InputRules.durationMinutes,
                            duration: true,
                            enabled: !saving),
                      const SizedBox(height: 20),
                      if (widget.listing?.status == 'active')
                        const Text('Changes need review before publication.'),
                      if (widget.listing?.status != 'active') ...[
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: saving || checkingIdentity
                              ? null
                              : () => _save(submitForReview: false),
                          child: const Text('Save Draft'),
                        ),
                      ],
                      const SizedBox(height: 12),
                      RentHubActionButton(
                        label: widget.listing?.status == 'active'
                            ? 'Save changes & submit for review'
                            : widget.listing == null
                                ? 'Save & Submit for Review'
                                : 'Save Changes & Resubmit',
                        loading: saving || checkingIdentity,
                        onPressed:
                            saving || checkingIdentity ? null : () => _save(),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ));
}

class LiveAvailabilityPage extends StatefulWidget {
  const LiveAvailabilityPage(this.listing, {super.key});

  final Listing listing;

  @override
  State<LiveAvailabilityPage> createState() => _LiveAvailabilityPageState();
}

class _LiveAvailabilityPageState extends State<LiveAvailabilityPage> {
  List<Map<String, dynamic>> ranges = [];
  List<Map<String, dynamic>> weeklyHours = [];
  bool loading = true;
  bool saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.listing.status != 'active') return;
    try {
      final data = await context
          .read<LiveRentHubController>()
          .getListingAvailability(widget.listing.id);
      ranges = ((data['manualUnavailableRanges'] as List?) ??
              (data['unavailableRanges'] as List?) ??
              const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
      weeklyHours = ((data['weeklyHours'] as List?) ?? const [])
          .map((item) => Map<String, dynamic>.from(item as Map))
          .toList();
    } catch (exception) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  void dispose() {
    super.dispose();
  }

  Future<void> _addRange() async {
    final today = DateTime.now();
    final start = await showDatePicker(
      context: context,
      initialDate: today.add(const Duration(days: 1)),
      firstDate: today,
      lastDate: today.add(const Duration(days: 730)),
    );
    if (start == null || !mounted) return;
    final lastDay = await showDatePicker(
      context: context,
      initialDate: start,
      firstDate: start,
      lastDate: start.add(const Duration(days: 365)),
    );
    if (lastDay == null || !mounted) return;
    final reason = TextEditingController();
    final value = await InputValidation.showFormDialog<String>(
      context: context,
      builder: (dialogContext) => rentHubDialog(
        title: const Text('Block these dates?'),
        content: TextFormField(
          controller: reason,
          decoration: (const InputDecoration(
            labelText: 'Reason (optional)',
            hintText: 'Maintenance or personal use',
          )).copyWith(counterText: '', errorMaxLines: 3),
          validator: InputRules.reasonOptional.validate,
          inputFormatters:
              InputValidation.formatters(InputRules.reasonOptional, reason),
          autovalidateMode: AutovalidateMode.onUserInteraction,
          maxLength: InputRules.reasonOptional.maxLength,
          maxLengthEnforcement: InputValidation.lengthEnforcement,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                InputValidation.popIfValid(dialogContext, reason.text.trim()),
            child: const Text('Block Dates'),
          ),
        ],
      ),
    );
    reason.dispose();
    if (value == null) return;
    setState(() {
      ranges.add({
        'start': calendarDateApiValue(start),
        'end': calendarDateApiValue(lastDay.add(const Duration(days: 1))),
        'reason': value,
      });
      ranges.sort(
        (left, right) => parseApiCalendarDate(left['start'] as String)
            .compareTo(parseApiCalendarDate(right['start'] as String)),
      );
    });
  }

  Future<void> _removeRange(int index) async {
    final accepted = await confirmAction(
      context,
      title: 'Remove blocked dates?',
      message: 'Renters will be able to request these dates again.',
      action: 'Remove',
      destructive: true,
    );
    if (accepted && mounted) setState(() => ranges.removeAt(index));
  }

  Future<void> _save() async {
    if (!InputValidation.validate(context)) return;
    setState(() => saving = true);
    try {
      await context.read<LiveRentHubController>().saveListingAvailability(
        widget.listing.id,
        {
          'unavailableRanges': ranges,
          'weeklyHours': weeklyHours,
        },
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

  String _date(String value, {bool exclusiveEnd = false}) {
    var date = parseApiCalendarDate(value);
    if (exclusiveEnd) date = date.subtract(const Duration(days: 1));
    return '${date.day}/${date.month}/${date.year}';
  }

  @override
  Widget build(BuildContext context) => widget.listing.status != 'active'
      ? Scaffold(
          appBar: AppBar(title: const Text('Availability')),
          body: RentHubFeedbackState(
            kind: FeedbackKind.empty,
            title: 'Availability opens after approval',
            message: widget.listing.status == 'pending_review'
                ? 'Your listing is being reviewed. You can manage its dates once it is approved.'
                : 'Publish an approved listing before managing its dates.',
          ),
        )
      : Scaffold(
          appBar: AppBar(title: const Text('Manage Availability')),
          bottomNavigationBar: SafeArea(
            minimum: const EdgeInsets.all(16),
            child: RentHubActionButton(
              label: 'Save Availability',
              loading: saving,
              onPressed: loading || saving ? null : _save,
            ),
          ),
          body: loading
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Text(widget.listing.title,
                        style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 16),
                    Row(
                      children: [
                        Expanded(
                          child: Text('Unavailable dates',
                              style: Theme.of(context).textTheme.titleMedium),
                        ),
                        TextButton.icon(
                          onPressed: _addRange,
                          icon: const Icon(Icons.add),
                          label: const Text('Block Dates'),
                        ),
                      ],
                    ),
                    if (ranges.isEmpty)
                      const MarketplaceSection(
                        child: Padding(
                          padding: EdgeInsets.all(16),
                          child: Text('No dates are currently blocked.'),
                        ),
                      )
                    else
                      for (var index = 0; index < ranges.length; index++)
                        MarketplaceSection(
                          child: ListTile(
                            leading: const Icon(Icons.event_busy_outlined),
                            title: Text(
                              '${_date(ranges[index]['start'] as String)} - ${_date(ranges[index]['end'] as String, exclusiveEnd: true)}',
                            ),
                            subtitle: Text(
                              (ranges[index]['reason'] as String?)?.isEmpty ??
                                      true
                                  ? 'Owner unavailable'
                                  : ranges[index]['reason'] as String,
                            ),
                            trailing: IconButton(
                              tooltip: 'Remove blocked dates',
                              onPressed: () => _removeRange(index),
                              icon: const Icon(Icons.delete_outline),
                            ),
                          ),
                        ),
                  ],
                ),
        );
}

class LivePromotionPage extends StatefulWidget {
  const LivePromotionPage(this.listing, {super.key});

  final Listing listing;

  @override
  State<LivePromotionPage> createState() => _LivePromotionPageState();
}

class _LivePromotionPageState extends State<LivePromotionPage> {
  late final label = TextEditingController(
    text: widget.listing.promotionLabel.isEmpty
        ? 'Limited-time deal'
        : widget.listing.promotionLabel,
  );
  late final discount = TextEditingController(
    text: widget.listing.promotionDiscountPercent == 0
        ? '10'
        : widget.listing.promotionDiscountPercent.toStringAsFixed(0),
  );
  late DateTime start = widget.listing.promotionStartsAt ?? DateTime.now();
  late DateTime end = widget.listing.promotionEndsAt ??
      DateTime.now().add(const Duration(days: 30));
  bool saving = false;

  @override
  void dispose() {
    label.dispose();
    discount.dispose();
    super.dispose();
  }

  Future<void> _pick(bool isStart) async {
    final selected = await showDatePicker(
      context: context,
      initialDate: isStart ? start : end,
      firstDate: DateTime.now().subtract(const Duration(days: 1)),
      lastDate: DateTime.now().add(const Duration(days: 730)),
    );
    if (selected == null) return;
    setState(() {
      if (isStart) {
        start = selected;
        if (!end.isAfter(start)) end = start.add(const Duration(days: 1));
      } else {
        end = selected;
      }
    });
  }

  Future<void> _save() async {
    if (!InputValidation.validate(context)) return;
    final percentage = double.tryParse(discount.text);
    if (label.text.trim().length < 2 ||
        percentage == null ||
        percentage < 5 ||
        percentage > 80 ||
        !end.isAfter(start)) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Check the promotion details.')),
      );
      return;
    }
    setState(() => saving = true);
    try {
      await context.read<LiveRentHubController>().saveListingPromotion(
        widget.listing.id,
        {
          'enabled': true,
          'label': label.text.trim(),
          'discountPercent': percentage,
          'startsAt': start.toUtc().toIso8601String(),
          'endsAt': end.add(const Duration(days: 1)).toUtc().toIso8601String(),
        },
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

  Future<void> _clear() async {
    final accepted = await confirmAction(
      context,
      title: 'Remove promotion?',
      message: 'Renters will see the regular listing price.',
      action: 'Remove',
      destructive: true,
    );
    if (!accepted || !mounted) return;
    await context
        .read<LiveRentHubController>()
        .clearListingPromotion(widget.listing.id);
    if (mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Promotion')),
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(widget.listing.title,
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 16),
              TextFormField(
                controller: label,
                decoration:
                    (const InputDecoration(labelText: 'Promotion label'))
                        .copyWith(counterText: '', errorMaxLines: 3),
                validator: InputRules.promotionLabel.validate,
                inputFormatters: InputValidation.formatters(
                    InputRules.promotionLabel, label),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                maxLength: InputRules.promotionLabel.maxLength,
                maxLengthEnforcement: InputValidation.lengthEnforcement,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: discount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration:
                    (const InputDecoration(labelText: 'Discount percentage'))
                        .copyWith(counterText: '', errorMaxLines: 3),
                validator: InputRules.discountPercentage.validate,
                inputFormatters: InputValidation.formatters(
                    InputRules.discountPercentage, discount),
                autovalidateMode: AutovalidateMode.onUserInteraction,
                maxLength: InputRules.discountPercentage.maxLength,
                maxLengthEnforcement: InputValidation.lengthEnforcement,
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Starts'),
                subtitle: Text('${start.day}/${start.month}/${start.year}'),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () => _pick(true),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ends'),
                subtitle: Text('${end.day}/${end.month}/${end.year}'),
                trailing: const Icon(Icons.calendar_today_outlined),
                onTap: () => _pick(false),
              ),
              if (!end.isAfter(start))
                const Text('End date must be after start date',
                    style: TextStyle(color: AppColors.error)),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: saving ? null : _save,
                child: Text(saving ? 'Saving…' : 'Save Promotion'),
              ),
              if (widget.listing.promotionLabel.isNotEmpty)
                TextButton(
                  onPressed: saving ? null : _clear,
                  child: const Text('Remove Promotion'),
                ),
            ],
          ),
        ),
      );
}

class LiveOwnerRequestsPage extends StatefulWidget {
  const LiveOwnerRequestsPage(
      {super.key, this.focusBookingId, this.focusRentalId, this.payment});
  final String? focusBookingId, focusRentalId;
  final Transaction? payment;

  @override
  State<LiveOwnerRequestsPage> createState() => _LiveOwnerRequestsPageState();
}

class _LiveOwnerRequestsPageState extends State<LiveOwnerRequestsPage> {
  String? _busyBookingId, _busyStatus;
  bool _submitting = false;

  Future<void> _decide(
    Booking booking,
    String status,
  ) async {
    if (_busyBookingId != null) return;
    setState(() {
      _busyBookingId = booking.id;
      _busyStatus = status;
    });
    final reason = TextEditingController();
    var confirmationHandled = false;
    void finishConfirmation(BuildContext dialogContext, bool accepted) {
      if (confirmationHandled ||
          accepted && !InputValidation.validate(dialogContext)) {
        return;
      }
      confirmationHandled = true;
      Navigator.pop(dialogContext, accepted);
    }

    try {
      final accepted = await InputValidation.showFormDialog<bool>(
        context: context,
        builder: (context) => rentHubDialog(
          title:
              Text('${status == 'approved' ? 'Approve' : 'Reject'} booking?'),
          content: status == 'rejected'
              ? TextFormField(
                  controller: reason,
                  decoration: (const InputDecoration(labelText: 'Reason'))
                      .copyWith(counterText: '', errorMaxLines: 3),
                  validator: InputRules.reason.validate,
                  inputFormatters:
                      InputValidation.formatters(InputRules.reason, reason),
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  maxLength: InputRules.reason.maxLength,
                  maxLengthEnforcement: InputValidation.lengthEnforcement,
                )
              : Text(
                  booking.listingType == 'physical'
                      ? 'Approve the booked dates for ${booking.listingTitle}. Submit condition photos on the booked day. The rental starts and payment is captured after the renter confirms receipt.'
                      : 'Confirm ${booking.listingTitle}. Payment will be captured when the service starts.',
                ),
          actions: [
            TextButton(
              onPressed: () => finishConfirmation(context, false),
              child: const Text('Back'),
            ),
            FilledButton(
              onPressed: () => finishConfirmation(context, true),
              child: Text(status == 'approved' ? 'Approve' : 'Reject'),
            ),
          ],
        ),
      );
      if (accepted == true && mounted) {
        if (status == 'rejected' && reason.text.trim().isEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('A rejection reason is required.')),
          );
        } else {
          setState(() => _submitting = true);
          try {
            await context.read<LiveRentHubController>().decideBooking(
                  booking.id,
                  status,
                  reason: reason.text,
                );
            if (mounted) {
              showMockSuccess(context,
                  'Booking ${status == 'approved' ? 'approved' : 'rejected'}');
            }
          } catch (exception) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(friendlyError(exception))));
            }
          }
        }
      }
    } finally {
      reason.dispose();
      if (mounted) {
        setState(() {
          _busyBookingId = null;
          _busyStatus = null;
          _submitting = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final focusBookingId = widget.focusBookingId;
    final focusRentalId = widget.focusRentalId;
    final controller = context.watch<LiveRentHubController>();
    final visibleBookings = (focusBookingId == null
            ? controller.bookingPageRecords(owner: true)
            : controller.ownerBookings)
        .where(
            (booking) => focusBookingId == null || booking.id == focusBookingId)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(
            focusBookingId == null ? 'Booking Requests' : 'Booking details'),
      ),
      bottomNavigationBar: focusBookingId == null
          ? const UserRecordPagination(collection: 'owner-bookings')
          : null,
      body: LiveBookingWorkspace(
        header: focusBookingId == null
            ? const BookingFiltersToolbar(collection: 'owner-bookings')
            : null,
        state: controller.ownerWorkspace,
        hasRecords: visibleBookings.isNotEmpty,
        onRetry: focusBookingId == null
            ? controller.loadOwner
            : () =>
                controller.refreshFocusedBooking(focusBookingId, focusRentalId),
        child: RefreshIndicator(
          onRefresh: focusBookingId == null
              ? controller.loadOwner
              : () => controller.refreshFocusedBooking(
                  focusBookingId, focusRentalId),
          child: visibleBookings.isEmpty
              ? ListView(children: [
                  if (controller
                      .filtersForBookings('owner-bookings')
                      .isFiltered)
                    const BookingFilterEmpty(collection: 'owner-bookings')
                  else
                    const SizedBox(
                        height: 360,
                        child: RentHubFeedbackState(
                            kind: FeedbackKind.empty,
                            title: 'No booking requests',
                            message: 'Renter requests will appear here.')),
                ])
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: visibleBookings.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final booking = visibleBookings[index];
                    final rental = controller.ownerRentals
                        .where((r) => r.bookingId == booking.id)
                        .firstOrNull;
                    if (focusBookingId == null) {
                      return LiveBookingSummaryCard(
                          booking: booking,
                          rental: rental,
                          owner: true,
                          onExpired: () =>
                              controller.loadUserRecords('owner-bookings'),
                          onDetails: () => openBookingDetails(context,
                              booking: booking,
                              rental: rental,
                              owner: true,
                              page: LiveOwnerRequestsPage(
                                  focusBookingId: booking.id,
                                  focusRentalId: rental?.id)));
                    }
                    return MarketplaceSection(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            BookingStatusHeader(
                                booking: booking,
                                rental: rental,
                                owner: true,
                                onExpired: () =>
                                    controller.refreshFocusedBooking(
                                        booking.id, rental?.id)),
                            if (rental != null)
                              OverdueRentalPanel(rental: rental, owner: true),
                            if (booking.listingType == 'physical' &&
                                booking.paymentStatus != 'unpaid')
                              MarketplaceSection(
                                  child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 12),
                                      child: RentalAppointments(
                                          pickupDate:
                                              rental?.start ?? booking.start,
                                          returnDate:
                                              rental?.end ?? booking.end,
                                          pickup: rental?.pickupTime ??
                                              booking.pickupTime,
                                          returnTime: rental?.returnTime ??
                                              booking.returnTime))),
                            RentalProgressPanel(
                                booking: booking,
                                rental: rental,
                                owner: true,
                                showSummary: false),
                            if (booking.listingType == 'service')
                              ServiceSchedule(
                                  start: booking.start, end: booking.end),
                            if (rental != null &&
                                rental.listingType == 'physical')
                              HandoverPhotosSection(
                                  rental: rental,
                                  owner: true,
                                  ownerName: booking.ownerName),
                            if (rental?.returnSubmission != null)
                              ReturnPhotosSection(rental: rental!),
                            BookingListingLink(booking: booking),
                            const SizedBox(height: 6),
                            Text('${booking.renterName} · ${booking.id}'),
                            BookingDetailLinks(children: [
                              BookingChatButton(
                                  booking: booking, owner: true, compact: true),
                              BookingLocationsButton(
                                  bookingId: booking.id, compact: true),
                              RentHubQuickAction(
                                  onPressed: () => openMarketplaceProfile(
                                      context, booking.renterId),
                                  icon: Icons.person_outline,
                                  label: 'Renter'),
                              RentHubQuickAction(
                                  onPressed: () =>
                                      showBookingAgreement(context, booking.id),
                                  icon: Icons.description_outlined,
                                  label: 'Agreement'),
                            ]),
                            for (final rental in controller.ownerRentals.where(
                                (rental) => rental.bookingId == booking.id))
                              _OwnerRentalCard(rental: rental, embedded: true),
                            if (booking.displayStatus == 'pending' &&
                                booking.paymentStatus != 'authorized')
                              const Text(
                                  'Waiting for the renter to complete payment.'),
                            LiveBookingPaymentDetails(
                                booking: booking,
                                selectedPayment: widget.payment),
                            if (_submitting && _busyBookingId == booking.id)
                              Padding(
                                padding: const EdgeInsets.only(top: 12),
                                child: Semantics(
                                  liveRegion: true,
                                  child: Row(children: [
                                    const SizedBox(
                                      width: 20,
                                      height: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                        child: Text(_busyStatus == 'approved'
                                            ? 'Approving booking…'
                                            : 'Rejecting booking…')),
                                  ]),
                                ),
                              ),
                            if (booking.displayStatus == 'pending' &&
                                controller.canManageBooking(booking)) ...[
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: OutlinedButton(
                                      onPressed: _busyBookingId != null
                                          ? null
                                          : () => _decide(booking, 'rejected'),
                                      child: Text(_submitting &&
                                              _busyStatus == 'rejected'
                                          ? 'Rejecting…'
                                          : 'Reject'),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: FilledButton(
                                      onPressed: _busyBookingId == null &&
                                              booking.paymentStatus ==
                                                  'authorized'
                                          ? () => _decide(
                                                booking,
                                                'approved',
                                              )
                                          : null,
                                      child: Text(_submitting &&
                                              _busyStatus == 'approved'
                                          ? 'Approving…'
                                          : 'Approve'),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}

class _OwnerRentalCard extends StatelessWidget {
  const _OwnerRentalCard(
      {super.key, required this.rental, this.embedded = false});
  final bool embedded;

  final Rental rental;

  Future<void> _run(
    BuildContext context,
    String action, {
    Map<String, dynamic>? body,
  }) async {
    final confirmation = switch (action) {
      'start-service' => (
          'Start this service?',
          'Confirm only when the booked service is actually starting.'
        ),
      'service-delivered' => (
          'Mark this service delivered?',
          'The renter will be asked to review and confirm completion.'
        ),
      'return-confirm' => (
          'Confirm the item has been returned?',
          'Inspect the item and compare the condition photos first. This confirms return with no deposit deduction. Report any issue before confirming: once completed, neither participant can open a new dispute.'
        ),
      'extension-decision' => (
          'Confirm the extension decision?',
          'This updates the renter’s extra-day request. Only approved, paid extra days extend the rental.'
        ),
      _ => null,
    };
    if (confirmation != null) {
      final accepted = await confirmAction(context,
          title: confirmation.$1, message: confirmation.$2);
      if (!accepted || !context.mounted) return;
    }
    try {
      await context.read<LiveRentHubController>().runRentalAction(
            rental,
            action,
            body: body,
            owner: true,
          );
      if (context.mounted) showMockSuccess(context, 'Rental status updated');
    } catch (exception) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(friendlyError(exception))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController>();
    var itemTitle =
        rental.listingType == 'service' ? 'Service booking' : 'Rental item';
    for (final listing in controller.ownerListings) {
      if (listing.id == rental.listingId && listing.title.trim().isNotEmpty) {
        itemTitle = listing.title;
        break;
      }
    }
    for (final booking in controller.ownerBookings) {
      if (booking.id == rental.bookingId &&
          booking.listingId == rental.listingId &&
          booking.listingTitle.trim().isNotEmpty) {
        itemTitle = booking.listingTitle;
        break;
      }
    }
    Widget? action, actionNote;
    List<Widget> extensionActions = [];
    if (rental.status == 'completed') {
      action = RentalReviewsButton(rental: rental, owner: true);
    } else if (rental.status == 'scheduled' && rental.awaitingReceipt) {
      actionNote = const Text('Waiting for renter confirmation',
          textAlign: TextAlign.start);
    } else if (rental.status == 'scheduled' &&
        rental.listingType == 'physical' &&
        rental.start != null &&
        calendarDate(rental.start!).isBefore(malaysiaCalendarToday())) {
      actionNote =
          const Text('Pickup day passed. Refresh to check the booking status.');
    } else if (rental.status == 'scheduled') {
      action = rental.listingType == 'service'
          ? ServiceStartButton(
              start: rental.start,
              onStart: () => _run(context, 'start-service'))
          : FilledButton(
              onPressed: () async {
                await openConditionRecord(context, rental, handover: true);
              },
              child: Text(handoverDayReached(rental)
                  ? 'Record handover'
                  : 'Prepare handover'),
            );
    } else if (rental.listingType == 'service' && rental.status == 'active') {
      action = FilledButton(
        onPressed: () => _run(context, 'service-delivered'),
        child: const Text('Mark Service Delivered'),
      );
    } else if (rental.status == 'return_submitted') {
      action = AsyncActionButton(
        onPressed: () => _run(
          context,
          'return-confirm',
          body: const {
            'condition': 'Good',
            'notes': 'Return inspected in the live Owner interface.',
            'depositDeduction': 0,
          },
        ),
        label: 'Confirm return',
        busyLabel: 'Confirming return',
      );
    } else if (rental.extensionStatus == 'pending') {
      extensionActions = [
        OutlinedButton(
          onPressed: () => _run(
            context,
            'extension-decision',
            body: {
              'status': 'rejected',
              'reason': 'The item is committed to another renter',
              if (rental.extension != null) 'extensionId': rental.extension!.id,
            },
          ),
          child: const Text('Reject Extension'),
        ),
        FilledButton(
          onPressed: rental.extension?.paymentStatus != 'authorized'
              ? null
              : () => _run(
                    context,
                    'extension-decision',
                    body: {
                      'status': 'approved',
                      if (rental.extension != null)
                        'extensionId': rental.extension!.id
                    },
                  ),
          child: const Text('Approve Extension'),
        ),
      ];
      actionNote = Text(
          rental.extension?.paymentStatus == 'authorized'
              ? 'Extra days: ${formatMoney(rental.extension!.amount)} · Payment ready'
              : 'Awaiting renter payment for extra days',
          textAlign: TextAlign.start);
    }
    final existingDispute =
        context.watch<LiveRentHubController>().disputeForRental(rental.id);
    final canDispute =
        existingDispute != null || controller.canStartDispute(rental);
    final disputeAction = canDispute
        ? OutlinedButton.icon(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) => LiveDisputePage(rental: rental, owner: true),
              ),
            ),
            icon: Icon(existingDispute == null
                ? Icons.gavel_outlined
                : Icons.manage_search_outlined),
            label: Text(
              existingDispute == null ? 'Raise Dispute' : 'View case',
            ),
          )
        : null;
    return MarketplaceSection(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!embedded) ...[
              Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: AppColors.blueSurface,
                        borderRadius: BorderRadius.circular(10)),
                    child: Icon(
                        rental.listingType == 'service'
                            ? Icons.design_services_outlined
                            : Icons.inventory_2_outlined,
                        color: AppColors.primary)),
                const SizedBox(width: 12),
                Expanded(
                    child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                      Text(itemTitle,
                          style: Theme.of(context)
                              .textTheme
                              .titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 4),
                      if (rental.start != null && rental.end != null)
                        Text(
                            formatDateRange(rental.start!, rental.end!,
                                service: rental.listingType == 'service'),
                            style: Theme.of(context).textTheme.bodySmall),
                      const SizedBox(height: 8),
                      StatusBadge(rentalStatusLabel(rental.status)),
                    ])),
                IconButton(
                    tooltip: 'View details',
                    icon: const Icon(Icons.arrow_forward),
                    onPressed: () async {
                      try {
                        final booking =
                            await controller.getBooking(rental.bookingId);
                        if (context.mounted) {
                          await openBookingDetails(context,
                              booking: booking,
                              rental: rental,
                              owner: true,
                              page: LiveOwnerRequestsPage(
                                  focusBookingId: rental.bookingId,
                                  focusRentalId: rental.id));
                        }
                      } catch (e) {
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(friendlyError(e))));
                        }
                      }
                    }),
              ]),
            ],
            if (rental.listingType == 'physical' && !embedded)
              Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: () => showBlockchainAgreement(context, rental),
                    icon: const Icon(Icons.receipt_long_outlined),
                    label: const Text('Agreement'),
                  ),
                ],
              ),
            if (actionNote != null)
              Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: SizedBox(width: double.infinity, child: actionNote)),
            if (action != null ||
                extensionActions.isNotEmpty ||
                disputeAction != null) ...[
              const SizedBox(height: 10),
              RentHubActionGroup(
                children: [
                  if (action != null) action,
                  ...extensionActions,
                  if (disputeAction != null) disputeAction,
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class LiveOwnerOrdersPage extends StatelessWidget {
  const LiveOwnerOrdersPage({super.key, this.overdueOnly = false});
  final bool overdueOnly;
  @override
  Widget build(BuildContext context) {
    final c = context.watch<LiveRentHubController>();
    final collection = overdueOnly ? 'owner-overdue' : 'owner-rentals';
    final records = overdueOnly ? c.ownerOverdueRecords : c.ownerOrderRecords;
    final state = c.userRecordPages[collection];
    return Scaffold(
        appBar: AppBar(
            title: Text(
                overdueOnly ? 'Overdue returns' : 'Rental and service orders'),
            bottom: UserRecordToolbar(collection: collection)),
        bottomNavigationBar: UserRecordPagination(collection: collection),
        body: Center(
            child: SizedBox(
                width: 1100,
                child: RefreshIndicator(
                    onRefresh: () => c.loadUserRecords(collection),
                    child: ListView.builder(
                        physics: const AlwaysScrollableScrollPhysics(),
                        padding: const EdgeInsets.all(16),
                        itemCount: records.length + 1,
                        itemBuilder: (_, i) => i == 0
                            ? Column(children: [
                                if (state?.loading == true)
                                  const LinearProgressIndicator(),
                                if (state?.error != null)
                                  MarketplaceSection(
                                      child: Padding(
                                          padding: const EdgeInsets.all(16),
                                          child: Column(children: [
                                            const Text(
                                                'Orders could not be refreshed.'),
                                            TextButton(
                                                onPressed: state?.loading ==
                                                        true
                                                    ? null
                                                    : () => c.loadUserRecords(
                                                        collection,
                                                        page: state!.page),
                                                child: const Text('Retry')),
                                          ]))),
                                if (records.isEmpty &&
                                    state?.loading != true &&
                                    state?.error == null)
                                  Padding(
                                      padding: const EdgeInsets.all(24),
                                      child: Column(children: [
                                        Text(overdueOnly
                                            ? 'No overdue returns.'
                                            : 'No orders on this page.'),
                                        if (overdueOnly)
                                          TextButton(
                                              onPressed: () => Navigator.push<
                                                      void>(
                                                  context,
                                                  MaterialPageRoute(
                                                      builder: (_) =>
                                                          const LiveOwnerOrdersPage())),
                                              child: const Text(
                                                  'View all orders')),
                                      ])),
                              ])
                            : Column(children: [
                                _OwnerRentalCard(rental: records[i - 1]),
                                if (overdueOnly)
                                  OverdueRentalPanel(
                                      rental: records[i - 1], owner: true),
                              ]))))));
  }
}
