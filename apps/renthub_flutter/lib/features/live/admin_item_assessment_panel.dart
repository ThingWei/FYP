import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/network/user_facing_error.dart';
import '../../shared/models/domain_models.dart';
import 'admin_item_vision_panel.dart';
import 'live_item_verification_panel.dart';
import 'live_renthub_controller.dart';

class AdminItemAssessmentPanel extends StatefulWidget {
  const AdminItemAssessmentPanel({super.key, required this.record});
  final Map record;
  @override
  State<AdminItemAssessmentPanel> createState() =>
      _AdminItemAssessmentPanelState();
}

class _AdminItemAssessmentPanelState extends State<AdminItemAssessmentPanel> {
  Map? fresh;
  bool busy = false;
  String? error;
  int generation = 0;
  late final int? account =
      context.read<LiveRentHubController?>()?.accountGeneration;

  Future<void> assess() async {
    final c = context.read<LiveRentHubController>();
    if (busy || c.profile?.roles.contains(UserRole.admin) != true) return;
    final account = c.accountGeneration, request = ++generation;
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final result = await c.api.request('POST',
          '/admin/listings/${Uri.encodeComponent('${widget.record['publicId'] ?? widget.record['id']}')}/local-assessment');
      if (mounted && c.accountGeneration == account && request == generation) {
        setState(() => fresh = result as Map);
      }
    } catch (e) {
      if (mounted && c.accountGeneration == account && request == generation) {
        setState(() => error = UserFacingError.from(e).message);
      }
    } finally {
      if (mounted && request == generation) setState(() => busy = false);
    }
  }

  @override
  void didUpdateWidget(covariant AdminItemAssessmentPanel old) {
    super.didUpdateWidget(old);
    if (old.record != widget.record) {
      generation++;
      fresh = null;
      busy = false;
      error = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = context.watch<LiveRentHubController?>();
    if (controller?.accountGeneration != account ||
        controller?.profile?.roles.contains(UserRole.admin) != true) {
      return const Text('Assessment unavailable for this account.');
    }
    final row = widget.record, evidence = fresh ?? row;
    final photos =
        (row['images'] as List? ?? const []).whereType<String>().toList();
    return Material(
        type: MaterialType.transparency,
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ItemVerificationPanel(
              listing: Listing.fromJson(Map<String, dynamic>.from({
                ...row,
                'itemVerification': Map<String, dynamic>.from(
                    evidence['itemVerification'] is Map
                        ? evidence['itemVerification'] as Map
                        : const {})
              })),
              forAdminReview: true),
          OutlinedButton.icon(
              onPressed: busy || photos.length < 3 ? null : assess,
              icon: busy
                  ? const SizedBox(
                      width: 20,
                      height: 20,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.memory_outlined),
              label: Text(busy ? 'Checking photos…' : 'Check photos')),
          if (error != null) Text(error!),
          const SizedBox(height: 12),
          AdminItemVisionPanel(
              key: ValueKey(fresh),
              listingId: '${row['publicId'] ?? row['id']}',
              photos: photos,
              initial: evidence['itemVisionReview'] is Map
                  ? evidence['itemVisionReview'] as Map
                  : null),
        ]));
  }
}
