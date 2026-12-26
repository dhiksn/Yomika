import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Settings kaca untuk dialog/sheet non-reader dengan warna dari
/// Theme.of(context).colorScheme, bukan warna bawaan package.
LiquidGlassSettings glassOverlaySettings(BuildContext context) {
  final theme = Theme.of(context);
  final scheme = theme.colorScheme;
  final isDark = theme.brightness == Brightness.dark;
  final base = isDark
      ? LiquidGlassSettings.ios27Dark
      : LiquidGlassSettings.ios27Light;
  return base.copyWith(
    glassColor: scheme.surfaceContainerHigh.withValues(
      alpha: isDark ? 0.88 : 0.90,
    ),
  );
}

Color glassOverlayBarrierColor(BuildContext context) {
  return Theme.of(context).colorScheme.scrim.withValues(alpha: 0.38);
}
