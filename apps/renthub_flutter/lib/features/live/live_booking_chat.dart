import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/network/user_facing_error.dart';
import '../../shared/models/domain_models.dart';
import 'live_chat_page.dart';
import 'live_renthub_controller.dart';

class BookingChatButton extends StatefulWidget {
  const BookingChatButton(
      {super.key, required this.booking, this.owner = false});
  final Booking booking;
  final bool owner;

  @override
  State<BookingChatButton> createState() => _BookingChatButtonState();
}

class _BookingChatButtonState extends State<BookingChatButton> {
  bool loading = false;

  bool canOpen(LiveRentHubController controller) {
    final participant =
        widget.owner ? widget.booking.ownerId : widget.booking.renterId;
    return participant.isNotEmpty && controller.profile?.id == participant;
  }

  Future<void> open() async {
    final controller = context.read<LiveRentHubController>();
    if (loading || !canOpen(controller)) return;
    final generation = controller.accountGeneration;
    final account = controller.profile?.id;
    final bookingId = widget.booking.id;
    bool current() =>
        mounted &&
        controller.accountGeneration == generation &&
        controller.profile?.id == account &&
        widget.booking.id == bookingId &&
        canOpen(controller);
    setState(() => loading = true);
    try {
      final conversation = await controller.bookingConversation(bookingId);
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
