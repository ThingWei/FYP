import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/network/user_facing_error.dart';
import 'live_renthub_controller.dart';
import '../renter/booking/booking_flow.dart' show formatMoney;

bool _validBreakdown(Map<String, dynamic> value) {
  bool amount(dynamic number) =>
      number is num && number.isFinite && number >= 0;
  if (!amount(value['total']) || value['currency'] != 'MYR') return false;
  if (value['mode'] == 'fixed') return true;
  return value['mode'] == 'distance' &&
      value['scope'] == 'dropoff_only' &&
      ['baseFee', 'perKm', 'distanceCharge', 'distanceKm']
          .every((key) => amount(value[key]));
}

class DeliveryFeeBreakdown extends StatelessWidget {
  const DeliveryFeeBreakdown({super.key, required this.value});
  final Map<String, dynamic> value;
  @override
  Widget build(BuildContext context) {
    final total = value['total'];
    if (!_validBreakdown(value)) {
      return const Text('Delivery details unavailable.');
    }
    Widget row(String label, num amount) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 8),
          Text(formatMoney(amount.toDouble()))
        ]));
    final distance = value['distanceKm'];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (value['mode'] == 'distance' &&
          distance is num &&
          distance.isFinite) ...[
        Text('Road route: ${distance.toStringAsFixed(1)} km'),
        row('Base fee', value['baseFee'] as num),
        row('Distance (${formatMoney((value['perKm'] as num).toDouble())}/km)',
            value['distanceCharge'] as num),
        const Text('Delivery to renter only. Return arranged separately.'),
      ],
      row(
          value['mode'] == 'distance'
              ? 'Total delivery fee'
              : 'Fixed delivery fee',
          total as num),
      if (value['mode'] == 'distance')
        Wrap(spacing: 8, children: [
          TextButton(
              onPressed: () => launchUrl(
                  Uri.parse('https://www.openstreetmap.org/copyright')),
              child: const Text('© OpenStreetMap contributors')),
          TextButton(
              onPressed: () => launchUrl(
                  Uri.parse('https://www.openstreetmap.org/fixthemap')),
              child: const Text('Map issue'))
        ]),
    ]);
  }
}

class DeliveryQuotePanel extends StatefulWidget {
  const DeliveryQuotePanel(
      {super.key,
      required this.listingId,
      required this.destination,
      required this.onChanged});
  final String listingId;
  final Map<String, dynamic>? destination;
  final ValueChanged<Map<String, dynamic>?> onChanged;
  @override
  State<DeliveryQuotePanel> createState() => _DeliveryQuotePanelState();
}

class _DeliveryQuotePanelState extends State<DeliveryQuotePanel> {
  int generation = 0;
  bool loading = false;
  String? error;
  Map<String, dynamic>? quote;
  Timer? expires;
  LiveRentHubController? controller;
  int? accountGeneration;
  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final current = context.watch<LiveRentHubController>();
    if (controller != null &&
        (controller != current ||
            accountGeneration != current.accountGeneration)) {
      final request = ++generation;
      expires?.cancel();
      quote = null;
      loading = false;
      error = 'Check the delivery fee for this account.';
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && request == generation) widget.onChanged(null);
      });
    }
    controller = current;
    accountGeneration = current.accountGeneration;
  }

  @override
  void didUpdateWidget(DeliveryQuotePanel old) {
    super.didUpdateWidget(old);
    if (old.listingId != widget.listingId ||
        jsonEncode(old.destination) != jsonEncode(widget.destination)) {
      schedule();
    }
  }

  void schedule() {
    generation++;
    expires?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) load();
    });
  }

  @override
  void dispose() {
    generation++;
    expires?.cancel();
    super.dispose();
  }

  Future<void> load() async {
    final request = ++generation,
        c = context.read<LiveRentHubController>(),
        account = c.accountGeneration;
    expires?.cancel();
    widget.onChanged(null);
    setState(() {
      quote = null;
      error = null;
      loading = widget.destination != null;
    });
    if (widget.destination == null) return;
    try {
      final data = Map<String, dynamic>.from(await c.api.request(
          'POST', '/bookings/delivery-quote', body: {
        'listingId': widget.listingId,
        'deliveryLocation': widget.destination
      }) as Map);
      if (!mounted || request != generation || account != c.accountGeneration) {
        return;
      }
      final expiry = DateTime.tryParse('${data['expiresAt']}');
      if (data['quoteId'] is! String ||
          !RegExp(r'^DQ-[a-f0-9]{32}$').hasMatch(data['quoteId']) ||
          !_validBreakdown(data) ||
          expiry == null ||
          !expiry.isAfter(DateTime.now())) {
        throw const FormatException('Invalid delivery quote');
      }
      setState(() => quote = data);
      widget.onChanged(data);
      expires = Timer(expiry.difference(DateTime.now()), () {
        if (!mounted ||
            request != generation ||
            account != c.accountGeneration) {
          return;
        }
        setState(() {
          quote = null;
          error = 'Delivery quote expired. Check the fee again.';
        });
        widget.onChanged(null);
      });
    } catch (exception) {
      if (mounted && request == generation && account == c.accountGeneration) {
        setState(() => error = friendlyError(exception));
      }
    } finally {
      if (mounted && request == generation && account == c.accountGeneration) {
        setState(() => loading = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 12),
      child: widget.destination == null
          ? const Text('Choose a delivery address to check the fee.')
          : loading
              ? const Row(children: [
                  SizedBox.square(
                      dimension: 18,
                      child: CircularProgressIndicator(strokeWidth: 2)),
                  SizedBox(width: 8),
                  Expanded(child: Text('Checking delivery fee…'))
                ])
              : error != null
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                          Text(error!),
                          TextButton(
                              onPressed: load,
                              child: const Text('Check delivery fee'))
                        ])
                  : quote == null
                      ? const SizedBox.shrink()
                      : DeliveryFeeBreakdown(value: quote!));
}
