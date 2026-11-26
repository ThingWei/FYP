import 'package:flutter/material.dart';

/// Keeps an in-flight form submission visible and prevents accidental changes.
class BlockingProgress extends StatelessWidget {
  const BlockingProgress(
      {super.key,
      required this.busy,
      required this.label,
      required this.child});
  final bool busy;
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => PopScope(
      canPop: !busy,
      child: Stack(fit: StackFit.expand, children: [
        ExcludeSemantics(
            excluding: busy,
            child: ExcludeFocus(excluding: busy, child: child)),
        if (busy) ...[
          ModalBarrier(
              dismissible: false,
              color: Theme.of(context).colorScheme.scrim.withValues(alpha: .4)),
          SafeArea(
              child: Center(
                  child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: _progressCard(context)))),
        ],
      ]));

  Widget _progressCard(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 360),
      child: Card(
          child: Padding(
              padding: const EdgeInsets.all(24),
              child: Semantics(
                  liveRegion: true,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const CircularProgressIndicator(),
                    const SizedBox(height: 24),
                    Text(label,
                        textAlign: TextAlign.center,
                        style: Theme.of(context).textTheme.titleMedium),
                    const SizedBox(height: 12),
                    const Text('Please wait while we finish this step.',
                        textAlign: TextAlign.center),
                  ])))));
}
