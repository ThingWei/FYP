import 'package:flutter/material.dart';
import 'dart:math' as math;
import '../../core/theme/app_theme.dart';

class RentHubQuickAction extends StatelessWidget {
  const RentHubQuickAction(
      {super.key,
      required this.label,
      required this.icon,
      this.onPressed,
      this.busy = false});
  final String label;
  final IconData icon;
  final VoidCallback? onPressed;
  final bool busy;
  @override
  Widget build(BuildContext context) => TextButton(
      onPressed: busy ? null : onPressed,
      style: TextButton.styleFrom(
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (busy)
          const SizedBox.square(
              dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
        else
          Icon(icon,
              size: 20,
              color: onPressed == null
                  ? Theme.of(context).disabledColor
                  : AppColors.primary),
        const SizedBox(height: 4),
        Text(label,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelMedium),
      ]));
}

class RentHubQuickActionBar extends StatelessWidget {
  const RentHubQuickActionBar({super.key, required this.children});
  final List<Widget> children;
  @override
  Widget build(BuildContext context) =>
      LayoutBuilder(builder: (context, constraints) {
        if (children.isEmpty) return const SizedBox.shrink();
        final minimum = 76 * MediaQuery.textScalerOf(context).scale(12) / 12;
        final columns =
            (constraints.maxWidth / minimum).floor().clamp(1, children.length);
        final width = math.min(
            112 * MediaQuery.textScalerOf(context).scale(12) / 12,
            (constraints.maxWidth - 4 * (columns - 1)) / columns);
        return Semantics(
            container: true,
            child: Wrap(
                alignment: WrapAlignment.center,
                spacing: 4,
                runSpacing: 4,
                children: children
                    .map((child) => SizedBox(width: width, child: child))
                    .toList()));
      });
}
