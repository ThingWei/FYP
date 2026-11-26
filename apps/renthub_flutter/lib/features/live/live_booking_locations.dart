import '../../shared/widgets/renthub_dialog.dart';
import '../../shared/widgets/renthub_quick_action_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/network/user_facing_error.dart';
import 'live_renthub_controller.dart';
import 'live_location_picker.dart';
import '../../shared/models/domain_models.dart';

Future<void> openListingArea(BuildContext context, Listing listing) async {
  if (listing.latitude == null || listing.longitude == null) return;
  await Navigator.push<void>(
      context,
      MaterialPageRoute(
          builder: (_) => LiveLocationView(
              api:
                  ListingLocationApi(context.read<LiveRentHubController>().api),
              approximate: listing.locationPrecision == 'approximate',
              location: ListingLocationSelection.fromJson({
                'label': listing.location,
                'coordinates': {
                  'latitude': listing.latitude,
                  'longitude': listing.longitude
                }
              }))));
}

class BookingLocationsButton extends StatefulWidget {
  const BookingLocationsButton(
      {super.key, required this.bookingId, this.compact = false});
  final String bookingId;
  final bool compact;
  @override
  State<BookingLocationsButton> createState() => _BookingLocationsButtonState();
}

class _BookingLocationsButtonState extends State<BookingLocationsButton> {
  bool loading = false;
  Future<void> _open() async {
    final account = context.read<LiveRentHubController>().profile?.id;
    final bookingId = widget.bookingId;
    setState(() => loading = true);
    try {
      final api = context.read<LiveRentHubController>().api;
      final data =
          await api.request('GET', '/bookings/${widget.bookingId}/locations');
      if (!mounted ||
          widget.bookingId != bookingId ||
          context.read<LiveRentHubController>().profile?.id != account) {
        return;
      }
      final places = <String, ListingLocationSelection>{};
      final states = data['locationStates'] is Map
          ? data['locationStates'] as Map
          : const {};
      for (final entry in {
        'pickupLocation': 'Pickup / owner venue',
        'serviceLocation': 'Service venue',
        'deliveryLocation': 'Delivery destination'
      }.entries) {
        if (data[entry.key] is Map &&
            (states.isEmpty || states[entry.key] == 'available')) {
          places[entry.value] = ListingLocationSelection.fromJson(
              Map<String, dynamic>.from(data[entry.key]));
        }
      }
      if (!mounted) return;
      await showDialog<void>(
          context: context,
          builder: (dialogContext) => rentHubDialog(
                  constraints: const BoxConstraints(maxWidth: 520),
                  title: const Text('Booking locations'),
                  content: SizedBox(
                      width: 440,
                      child: SingleChildScrollView(
                          child:
                              Column(mainAxisSize: MainAxisSize.min, children: [
                        if (states.values.contains('hidden_until_approval') ||
                            states.isEmpty && data['shared'] != true)
                          const Text(
                              'The other person’s exact location is shared after approval.'),
                        if (states.values.contains('missing_pin'))
                          const Text(
                              'A location pin was not saved with this booking. Ask the other person to confirm the meeting point in Messages. Existing bookings do not move when a listing address is edited.'),
                        if (states.isNotEmpty &&
                            states.values
                                .every((value) => value == 'not_required'))
                          const Text(
                              'This booking does not need a physical meeting location.'),
                        if (places.isEmpty &&
                            states.isEmpty &&
                            data['shared'] == true)
                          const Text(
                              'A location was not saved with this booking. Contact the other person in Messages to arrange the meeting point.'),
                        for (final entry in places.entries)
                          ListTile(
                              title: Text(entry.key),
                              subtitle: Text(entry.value.label),
                              trailing: const Icon(Icons.map_outlined),
                              onTap: () => Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                      builder: (_) => LiveLocationView(
                                          api: ListingLocationApi(api),
                                          location: entry.value)))),
                      ]))),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: const Text('Close'))
                  ]));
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
  Widget build(BuildContext context) => widget.compact
      ? RentHubQuickAction(
          label: 'Location',
          icon: Icons.map_outlined,
          busy: loading,
          onPressed: _open)
      : TextButton.icon(
          style: TextButton.styleFrom(minimumSize: const Size(48, 48)),
          onPressed: loading ? null : _open,
          icon: const Icon(Icons.map_outlined),
          label: Text(loading ? 'Loading…' : 'Location'));
}

class BookingDetailLinks extends StatelessWidget {
  const BookingDetailLinks({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      RentHubQuickActionBar(children: children);
}

class LiveLocationView extends StatelessWidget {
  const LiveLocationView(
      {super.key,
      required this.api,
      required this.location,
      this.approximate = false});
  final ListingLocationApi api;
  final ListingLocationSelection location;
  final bool approximate;
  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title: Text(approximate ? 'Approximate area' : 'Confirmed location')),
      body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            Text(location.label),
            if (location.addressLine2.isNotEmpty) Text(location.addressLine2),
            if (approximate)
              const Text(
                  'The exact pickup point is shared after booking approval.'),
            const SizedBox(height: 16),
            Expanded(
                child: FutureBuilder<Map<String, dynamic>>(
                    future: api.configuration(),
                    builder: (context, snapshot) {
                      if (snapshot.hasError ||
                          snapshot.data?['enabled'] == false) {
                        return const Center(
                            child: Text(
                                'The map is unavailable. Your saved location has not changed.'));
                      }
                      if (!snapshot.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      return FlutterMap(
                          options: MapOptions(
                              initialCenter: location.point,
                              initialZoom: approximate ? 13 : 18,
                              maxZoom: 18),
                          children: [
                            TileLayer(
                                urlTemplate: snapshot.data!['tileUrl'],
                                userAgentPackageName: 'com.weith.renthub',
                                panBuffer: 0,
                                keepBuffer: 0),
                            MarkerLayer(markers: [
                              Marker(
                                  point: location.point,
                                  child:
                                      const Icon(Icons.location_pin, size: 40))
                            ])
                          ]);
                    })),
            TextButton(
                onPressed: () => launchUrl(
                    Uri.parse('https://www.openstreetmap.org/copyright')),
                child: const Text('© OpenStreetMap contributors'))
          ])));
}
