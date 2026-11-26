import 'dart:async';
import 'package:flutter/material.dart';
import '../../shared/widgets/async_action_button.dart';
import 'live_appointments.dart';

class ServiceStartButton extends StatefulWidget {
  const ServiceStartButton(
      {super.key, required this.start, required this.onStart, this.clock});
  final DateTime? start;
  final Future<void> Function() onStart;
  final DateTime Function()? clock;

  @override
  State<ServiceStartButton> createState() => _ServiceStartButtonState();
}

class _ServiceStartButtonState extends State<ServiceStartButton> {
  Timer? timer;
  DateTime get now => widget.clock?.call() ?? DateTime.now();
  bool get available => widget.start != null && !now.isBefore(widget.start!);

  @override
  void initState() {
    super.initState();
    schedule();
  }

  @override
  void didUpdateWidget(ServiceStartButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    schedule();
  }

  void schedule() {
    timer?.cancel();
    if (widget.start == null || available) return;
    final remaining = widget.start!.difference(now);
    timer = Timer(
        remaining > const Duration(seconds: 30)
            ? const Duration(seconds: 30)
            : remaining, () {
      if (!mounted) return;
      setState(() {});
      schedule();
    });
  }

  @override
  void dispose() {
    timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        AsyncActionButton(
            label: 'Start Service',
            busyLabel: 'Starting service',
            icon: Icons.play_arrow,
            onPressed: available
                ? () async {
                    if (available) await widget.onStart();
                  }
                : null),
        if (!available) ...[
          const SizedBox(height: 8),
          Text(
              widget.start == null
                  ? 'The service start time is missing. Refresh the booking.'
                  : 'Available from ${serviceAppointmentText(widget.start!)} (Malaysia time).',
              style: Theme.of(context).textTheme.bodySmall),
        ],
      ]);
}
