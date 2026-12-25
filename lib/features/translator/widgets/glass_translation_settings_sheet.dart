import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/glass_overlay_style.dart';
import 'translation_settings_sheet.dart';

/// Varian non-reader untuk membuka TranslationSettingsSheet sebagai sheet kaca.
/// File TranslationSettingsSheet lama tetap dipakai reader tanpa perubahan.
Future<void> showGlassTranslationSettingsSheet(BuildContext context) async {
  final scheme = Theme.of(context).colorScheme;
  await GlassModalSheet.show<void>(
    context: context,
    settings: glassOverlaySettings(context),
    expandedColor: scheme.surface,
    expandedDarkColor: scheme.surface,
    barrierColor: glassOverlayBarrierColor(context),
    detents: const {GlassSheetDetent.fitted},
    initialState: GlassSheetState.half,
    mode: GlassSheetMode.dismissible,
    isDismissible: true,
    horizontalMargin: 0,
    bottomMargin: 0,
    topBorderRadius: 20,
    bottomBorderRadius: 0,
    fullTopBorderRadius: 20,
    fullBottomBorderRadius: 0,
    showDragIndicator: false,
    builder: (_) => const Material(
      type: MaterialType.transparency,
      child: TranslationSettingsSheet(),
    ),
  );
}
