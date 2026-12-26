import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/glass_modal_style.dart';
import 'translation_settings_sheet.dart';

/// Varian non-reader untuk membuka TranslationSettingsSheet sebagai sheet kaca.
/// File TranslationSettingsSheet lama tetap dipakai reader tanpa perubahan.
Future<void> showGlassTranslationSettingsSheet(BuildContext context) async {
  await showSolidBottomSheet<void>(
    context: context,
    // TranslationSettingsSheet sudah menggambar drag handle sendiri.
    showDragHandle: false,
    builder: (_) => const TranslationSettingsSheet(),
  );
}
