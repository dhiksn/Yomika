import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../providers/glass_effects_provider.dart';

/// Menyediakan konfigurasi kaca untuk seluruh route tanpa mengubah tema
/// Material aplikasi. Mode normal dibatasi standard; mode "Kurangi efek kaca"
/// memaksa scope adaptif terdekat dan theme ke minimal agar tidak dinaikkan
/// kembali oleh adaptiveQuality di root.
class GlassThemeBridge extends ConsumerWidget {
  final Widget child;

  const GlassThemeBridge({super.key, required this.child});

  static final GlassThemeData standardTheme =
      GlassThemeData.simple(quality: GlassQuality.standard);

  static const GlassThemeData reducedTheme = GlassThemeData.minimal();

  static const GlassAdaptiveScopeConfig adaptiveConfig =
      GlassAdaptiveScopeConfig(
    minQuality: GlassQuality.minimal,
    maxQuality: GlassQuality.standard,
    initialQuality: GlassQuality.standard,
  );

  static const GlassAdaptiveScopeConfig reducedAdaptiveConfig =
      GlassAdaptiveScopeConfig(
    minQuality: GlassQuality.minimal,
    maxQuality: GlassQuality.minimal,
    initialQuality: GlassQuality.minimal,
    allowStepUp: false,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reduceGlass = ref.watch(glassEffectsProvider);
    final config = reduceGlass ? reducedAdaptiveConfig : adaptiveConfig;
    final theme = reduceGlass ? reducedTheme : standardTheme;

    // Struktur tree sengaja selalu sama; toggle hanya mengubah konfigurasi
    // agar Navigator dan state layar di bawahnya tidak ikut di-remount.
    return GlassAdaptiveScope(
      minQuality: config.minQuality,
      maxQuality: config.maxQuality,
      initialQuality: config.initialQuality,
      allowStepUp: config.allowStepUp,
      child: GlassTheme(
        data: theme,
        child: child,
      ),
    );
  }
}
