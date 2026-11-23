import '../../shared/widgets/renthub_dialog.dart';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_theme.dart';
import '../../shared/models/domain_models.dart';
import 'live_renthub_controller.dart';
import 'live_listing_image.dart';

enum ListingViewMode { carousel, grid, list }

class ListingCollectionPage extends StatefulWidget {
  const ListingCollectionPage(
      {super.key,
      required this.title,
      required this.items,
      required this.onOpen,
      this.actions});
  final String title;
  final List<Listing> items;
  final ValueChanged<Listing> onOpen;
  final Widget Function(Listing)? actions;
  @override
  State<ListingCollectionPage> createState() => _ListingCollectionPageState();
}

class _ListingCollectionPageState extends State<ListingCollectionPage> {
  ListingViewMode mode = ListingViewMode.grid;
  int visible = 16;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Align(
            alignment: Alignment.centerRight,
            child: ListingViewSwitcher(
                value: mode,
                onChanged: (value) => setState(() => mode = value))),
        ListingCollection(
            items: widget.items.take(visible).toList(),
            mode: mode,
            onOpen: widget.onOpen,
            actions: widget.actions),
        if (widget.items.length > visible)
          TextButton(
              onPressed: () => setState(() => visible += 16),
              child: const Text('Show more')),
      ]));
}

class ListingViewSwitcher extends StatelessWidget {
  const ListingViewSwitcher(
      {super.key,
      required this.value,
      required this.onChanged,
      this.carousel = false});
  final ListingViewMode value;
  final ValueChanged<ListingViewMode> onChanged;
  final bool carousel;
  @override
  Widget build(BuildContext context) =>
      Row(mainAxisSize: MainAxisSize.min, children: [
        if (carousel)
          IconButton(
              tooltip: 'Swipe view',
              isSelected: value == ListingViewMode.carousel,
              onPressed: () => onChanged(ListingViewMode.carousel),
              icon: const Icon(Icons.view_carousel_outlined)),
        IconButton(
            tooltip: 'Grid view',
            isSelected: value == ListingViewMode.grid,
            onPressed: () => onChanged(ListingViewMode.grid),
            icon: const Icon(Icons.grid_view_outlined)),
        IconButton(
            tooltip: 'List view',
            isSelected: value == ListingViewMode.list,
            onPressed: () => onChanged(ListingViewMode.list),
            icon: const Icon(Icons.view_list_outlined)),
      ]);
}

class ListingCollection extends StatelessWidget {
  const ListingCollection(
      {super.key,
      required this.items,
      required this.onOpen,
      this.actions,
      this.mode = ListingViewMode.list});
  final List<Listing> items;
  final ValueChanged<Listing> onOpen;
  final Widget Function(Listing)? actions;
  final ListingViewMode mode;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        context.watch<LiveRentHubController>();
        if (mode == ListingViewMode.list) {
          return Column(children: [
            for (final item in items)
              Card(
                  key: ValueKey(item.id),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                      onTap: () => onOpen(item),
                      child: Padding(
                          padding: const EdgeInsets.all(8),
                          child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                SizedBox(
                                    width: 72,
                                    child: ListingCardPhoto(
                                        listing: item,
                                        showBadges: false,
                                        showReason: false)),
                                const SizedBox(width: 8),
                                Expanded(
                                    child: ListingCardSummary(
                                        listing: item,
                                        showBadges: true,
                                        actions: actions?.call(item))),
                              ]))))
          ]);
        }
        final columns = (box.maxWidth / 180).floor().clamp(2, 8);
        final width = (box.maxWidth - (columns - 1) * 8) / columns;
        final theme = Theme.of(context).textTheme;
        double measure(String text, TextStyle? style, int lines) {
          final painter = TextPainter(
              text: TextSpan(text: text, style: style),
              maxLines: lines,
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context))
            ..layout(maxWidth: math.max(1, width - 16));
          final height = painter.height;
          painter.dispose();
          return height;
        }

        final height = items
            .fold<double>(
                width,
                (height, item) => math.max(
                    height,
                    width +
                        16 +
                        4 +
                        measure(item.title, theme.titleSmall, 2) +
                        measure(
                            'RM ${item.displayPrice.toStringAsFixed(2)} / ${item.priceUnit}',
                            theme.bodyMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                            2) +
                        (item.recommendationAvailability.isEmpty
                            ? 0
                            : measure(
                                'Check availability', theme.bodySmall, 1)) +
                        (actions == null ? 0 : 48)))
            .ceilToDouble();
        Widget card(int i) => ListingProductCard(
            key: ValueKey(items[i].id),
            listing: items[i],
            onOpen: () => onOpen(items[i]),
            actions: actions?.call(items[i]));
        if (mode == ListingViewMode.carousel) {
          return SizedBox(
              height: height,
              child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: items.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => SizedBox(
                      key: ValueKey(items[i].id),
                      width: width,
                      child: card(i))));
        }
        return GridView.builder(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemCount: items.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: columns,
                mainAxisExtent: height,
                crossAxisSpacing: 8,
                mainAxisSpacing: 8),
            itemBuilder: (_, i) => card(i));
      });
}

class ListingCardPhoto extends StatelessWidget {
  const ListingCardPhoto(
      {super.key,
      required this.listing,
      this.showBadges = true,
      this.showReason = true});
  final Listing listing;
  final bool showBadges;
  final bool showReason;
  @override
  Widget build(BuildContext context) {
    final fallback = Center(
        child: Icon(
            listing.isService
                ? Icons.design_services_outlined
                : Icons.inventory_2_outlined,
            size: 36,
            color: AppColors.primary));
    return AspectRatio(
        aspectRatio: 1,
        child: Stack(fit: StackFit.expand, children: [
          ColoredBox(
              color: AppColors.primaryLight,
              child: listing.images.isEmpty
                  ? fallback
                  : LiveListingImage(
                      key: ValueKey((listing.id, listing.images.first)),
                      reference: listing.images.first,
                      publicPhoto: true,
                      fit: BoxFit.cover,
                      label: listing.title)),
          if (showBadges)
            Positioned(
                left: 4,
                right: 4,
                top: 4,
                child: Wrap(spacing: 4, runSpacing: 4, children: [
                  if (listing.promotionActive) _ListingBadge('Promoted'),
                ])),
          if (listing.verified)
            const Positioned(
                right: 4,
                bottom: 4,
                child: Tooltip(
                    message: 'Verified listing',
                    child: Icon(Icons.verified,
                        color: AppColors.success, size: 24))),
          if (showReason && listing.recommendationReason.isNotEmpty)
            Positioned(
                left: 0,
                bottom: 0,
                child: IconButton(
                    tooltip: 'Why this item?',
                    style: IconButton.styleFrom(
                        minimumSize: const Size(48, 48),
                        backgroundColor: Colors.transparent,
                        foregroundColor: AppColors.primary),
                    onPressed: () => _showListingReason(context, listing),
                    icon: const Icon(Icons.info_outline, size: 20))),
        ]));
  }
}

class ListingCardSummary extends StatelessWidget {
  const ListingCardSummary(
      {super.key,
      required this.listing,
      this.actions,
      this.fillHeight = false,
      this.showBadges = false});
  final Listing listing;
  final Widget? actions;
  final bool showBadges;
  final bool fillHeight;
  @override
  Widget build(BuildContext context) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: fillHeight ? MainAxisSize.max : MainAxisSize.min,
          children: [
            Text(
                'RM ${listing.displayPrice.toStringAsFixed(2)} / ${listing.priceUnit}',
                maxLines: 2,
                style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.primaryDark, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(listing.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.titleSmall),
            if (showBadges && listing.promotionActive)
              Wrap(spacing: 4, runSpacing: 4, children: [
                if (listing.promotionActive) const _ListingBadge('Promoted'),
              ]),
            if (listing.recommendationAvailability.isNotEmpty)
              Tooltip(
                  message: listing.recommendationAvailability,
                  child: Text(
                      listing.recommendationAvailability
                              .startsWith('Available today')
                          ? 'Available today'
                          : 'Check availability',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall)),
            if (fillHeight && actions != null) const Spacer(),
            if (actions != null)
              IconButtonTheme(
                  data: IconButtonThemeData(
                      style: IconButton.styleFrom(
                          minimumSize: const Size(48, 48))),
                  child: actions!),
          ]);
}

class ListingProductCard extends StatelessWidget {
  const ListingProductCard(
      {super.key, required this.listing, required this.onOpen, this.actions});
  final Listing listing;
  final VoidCallback onOpen;
  final Widget? actions;
  @override
  Widget build(BuildContext context) => Material(
      color: AppColors.background,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
          onTap: onOpen,
          child: LayoutBuilder(builder: (context, box) {
            Widget summary(bool fill) => Padding(
                padding: const EdgeInsets.all(8),
                child: ListingCardSummary(
                    listing: listing, actions: actions, fillHeight: fill));
            return Column(
                mainAxisSize:
                    box.hasBoundedHeight ? MainAxisSize.max : MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  ListingCardPhoto(listing: listing),
                  if (box.hasBoundedHeight)
                    Expanded(child: summary(true))
                  else
                    summary(false),
                ]);
          })));
}

class _ListingBadge extends StatelessWidget {
  const _ListingBadge(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
      decoration: BoxDecoration(
          color: AppColors.background, borderRadius: BorderRadius.circular(6)),
      child: Text(text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall));
}

Future<void> _showListingReason(BuildContext context, Listing listing) =>
    showDialog<void>(
        context: context,
        builder: (context) => rentHubDialog(
                title: const Text('Why this item?'),
                content: SingleChildScrollView(
                    child: Text([
                  listing.recommendationReason,
                  listing.recommendationAvailability
                ].where((text) => text.isNotEmpty).join('\n\n'))),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Close'))
                ]));
