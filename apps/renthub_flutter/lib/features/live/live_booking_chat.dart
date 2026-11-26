import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../shared/widgets/renthub_quick_action_bar.dart';
import '../../core/network/user_facing_error.dart';
import '../../shared/models/domain_models.dart';
import 'live_chat_page.dart';
import 'live_renthub_controller.dart';

class BookingChatButton extends StatefulWidget {
  const BookingChatButton(
      {super.key,
      required Booking this.booking,
      this.owner = false,
      this.compact = false})
      : listing = null;
  const BookingChatButton.forListing(
      {super.key, required Listing this.listing, this.compact = false})
      : booking = null,
        owner = false;
  final Booking? booking;
  final Listing? listing;
  final bool owner;
  final bool compact;

  @override
  State<BookingChatButton> createState() => _BookingChatButtonState();
}

class _BookingChatButtonState extends State<BookingChatButton> {
  bool loading = false;

  bool canOpen(LiveRentHubController controller) {
    final listing = widget.listing;
    if (listing != null) {
      return controller.profile?.roles.contains(UserRole.renter) == true &&
          listing.ownerId.isNotEmpty &&
          controller.profile?.id != listing.ownerId &&
          listing.status == 'active';
    }
    final participant =
        widget.owner ? widget.booking!.ownerId : widget.booking!.renterId;
    return participant.isNotEmpty && controller.profile?.id == participant;
  }

  Future<void> open() async {
    final controller = context.read<LiveRentHubController>();
    if (loading || !canOpen(controller)) return;
    final generation = controller.accountGeneration;
    final account = controller.profile?.id;
    final sourceId = widget.booking?.id ?? widget.listing!.id;
    bool current() =>
        mounted &&
        controller.accountGeneration == generation &&
        controller.profile?.id == account &&
        (widget.booking?.id ?? widget.listing?.id) == sourceId &&
        canOpen(controller);
    setState(() => loading = true);
    try {
      final conversation = widget.listing == null
          ? await controller.bookingConversation(sourceId)
          : await controller.listingConversation(sourceId);
      if (!mounted || !current()) return;
      await Navigator.push<void>(
          context,
          MaterialPageRoute(
              builder: (_) => LiveChatPage(conversation: conversation)));
    } catch (error) {
      if (mounted && current()) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Could not open chat. ${friendlyError(error)}')));
      }
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!canOpen(context.watch<LiveRentHubController>())) {
      return const SizedBox.shrink();
    }
    if (widget.compact) {
      return RentHubQuickAction(
          label: 'Chat',
          icon: Icons.chat_bubble_outline,
          onPressed: open,
          busy: loading);
    }
    return TextButton.icon(
        onPressed: loading ? null : open,
        icon: loading
            ? const SizedBox.square(
                dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.chat_bubble_outline),
        label: Text(loading
            ? 'Opening chat…'
            : widget.owner
                ? 'Chat with renter'
                : 'Chat with Owner'));
  }
}
