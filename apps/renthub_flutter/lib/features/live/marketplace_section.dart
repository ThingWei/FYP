import 'package:flutter/material.dart';
import '../../core/theme/app_theme.dart';

/// A content section in the marketplace's continuous page layout.
/// Explicit warning colours are retained; this is not an interactive card.
class MarketplaceSection extends StatelessWidget {
  const MarketplaceSection({super.key, this.child, this.color});
  final Widget? child;
  final Color? color;
  @override
  Widget build(BuildContext context) => Material(
        color: color ?? AppColors.background,
        shape: const Border(bottom: BorderSide(color: AppColors.border)),
        child: child,
      );
}
