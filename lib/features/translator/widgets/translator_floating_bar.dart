import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../providers/translator_settings_provider.dart';
import 'translation_settings_sheet.dart';

/// Compact floating pill control bar for the manga translator inside the reader.
///
/// Actions (left to right):
/// 1. Eye: toggle showing/hiding translated pages vs original image.
/// 2. Translate: open [TranslationSettingsSheet].
/// 3. Play: open page picker to translate specific pages.
/// 4. Close: dismiss this floating bar.
class TranslatorFloatingBar extends ConsumerWidget {
  final bool visible;
  final VoidCallback onSelectPagesToTranslate;
  final VoidCallback onClose;

  const TranslatorFloatingBar({
    super.key,
    required this.visible,
    required this.onSelectPagesToTranslate,
    required this.onClose,
  });

  void _toggleTranslationVisibility(WidgetRef ref) {
    final mode = ref.read(translationModeProvider);
    final nextMode = mode == 'translated' ? 'original' : 'translated';
    ref.read(translationModeProvider.notifier).setMode(nextMode);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final isEnabled = ref.watch(autoTranslateEnabledProvider);
    final hasSelected = ref.watch(
      selectedTranslatePagesProvider.select((s) => s.isNotEmpty),
    );
    final mode = ref.watch(translationModeProvider);
    final isShowingTranslation = (isEnabled || hasSelected) && mode == 'translated';

    return IgnorePointer(
      ignoring: !visible,
      child: AnimatedOpacity(
        opacity: visible ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
        child: AnimatedScale(
          scale: visible ? 1.0 : 0.92,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          child: Material(
            color: const Color(0xF044464C),
            elevation: 8,
            shadowColor: Colors.black.withValues(alpha: 0.45),
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _BarIconButton(
                    icon: isShowingTranslation
                        ? Icons.visibility_rounded
                        : Icons.visibility_off_rounded,
                    color: isShowingTranslation
                        ? theme.colorScheme.primary
                        : Colors.white.withValues(alpha: 0.85),
                    tooltip: isShowingTranslation
                        ? 'Lihat gambar asli'
                        : 'Lihat hasil terjemahan',
                    onTap: () => _toggleTranslationVisibility(ref),
                  ),
                  _BarIconButton(
                    icon: Icons.translate_rounded,
                    color: Colors.white.withValues(alpha: 0.9),
                    tooltip: 'Pengaturan translator',
                    onTap: () => TranslationSettingsSheet.show(context),
                  ),
                  _BarIconButton(
                    icon: Icons.play_arrow_rounded,
                    iconSize: 28,
                    color: Colors.white.withValues(alpha: 0.9),
                    tooltip: 'Pilih halaman untuk diterjemahkan',
                    onTap: onSelectPagesToTranslate,
                  ),
                  _BarIconButton(
                    icon: Icons.close_rounded,
                    color: Colors.white.withValues(alpha: 0.85),
                    tooltip: 'Tutup kontrol translator',
                    onTap: onClose,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _BarIconButton extends StatelessWidget {
  final IconData icon;
  final double iconSize;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _BarIconButton({
    required this.icon,
    this.iconSize = 22,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkResponse(
        onTap: onTap,
        radius: 22,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Center(
            child: Icon(icon, size: iconSize, color: color),
          ),
        ),
      ),
    );
  }
}
