import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/page_translation_provider.dart';
import '../providers/translator_settings_provider.dart';
import '../services/manga_translator_engine.dart';

/// Overlay widget that replaces a manga page with its server-translated image
/// from manga-api when Auto Translate is active.
///
/// Uses [IgnorePointer] on the translated image and loading badge so all touch
/// events (tap navigation, scroll, zoom, long press) pass directly to the reader.
class TranslatedPageOverlay extends ConsumerWidget {
  final Widget child;
  final File? imageFile;
  final String pageKey;
  final BoxFit fit;
  final VoidCallback? onToggleMode;

  const TranslatedPageOverlay({
    super.key,
    required this.child,
    required this.imageFile,
    required this.pageKey,
    this.fit = BoxFit.contain,
    this.onToggleMode,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAutoTranslateEnabled = ref.watch(autoTranslateEnabledProvider);
    final isPageSelected = ref.watch(
      selectedTranslatePagesProvider.select((s) => s.contains(pageKey)),
    );
    final translationMode = ref.watch(translationModeProvider);
    final isPeekingOriginal = ref.watch(peekOriginalActiveProvider);
    final sourceLang = ref.watch(sourceLanguageProvider);
    final targetLang = ref.watch(targetLanguageProvider);
    final provider = ref.watch(translatorEngineProvider);

    if ((!isAutoTranslateEnabled && !isPageSelected) ||
        translationMode == 'original' ||
        isPeekingOriginal ||
        imageFile == null ||
        !imageFile!.existsSync()) {
      return child;
    }

    final request = TranslationPageRequest(
      imageFile: imageFile!,
      pageKey: pageKey,
      sourceLanguage: sourceLang,
      targetLanguage: targetLang,
      provider: provider,
    );

    final translationAsync = ref.watch(pageTranslationProvider(request));

    final topOffset = fit == BoxFit.contain
        ? MediaQuery.viewPaddingOf(context).top + 44.0
        : 12.0;

    return Stack(
      fit: StackFit.passthrough,
      children: [
        child,
        translationAsync.when(
          data: (result) {
            final path = result.translatedImagePath;
            if (path == null || path.isEmpty) return const SizedBox.shrink();
            final file = File(path);
            if (!file.existsSync()) return const SizedBox.shrink();

            return Positioned.fill(
              child: IgnorePointer(
                child: Image.file(
                  file,
                  fit: fit,
                  gaplessPlayback: true,
                  filterQuality: FilterQuality.low,
                ),
              ),
            );
          },
          loading: () => Positioned(
            top: topOffset,
            right: 12,
            child: Material(
              color: Colors.black.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () {
                  MangaTranslatorEngine.cancelPage(pageKey);
                  ref
                      .read(selectedTranslatePagesProvider.notifier)
                      .removePage(pageKey);
                  if (ref.read(autoTranslateEnabledProvider)) {
                    ref
                        .read(autoTranslateEnabledProvider.notifier)
                        .setEnabled(false);
                  }
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: Colors.white24, width: 0.8),
                  ),
                  child: const Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      ),
                      SizedBox(width: 6),
                      Text(
                        'Menerjemahkan...',
                        style: TextStyle(color: Colors.white, fontSize: 11),
                      ),
                      SizedBox(width: 6),
                      Icon(
                        Icons.close_rounded,
                        size: 14,
                        color: Colors.white70,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          error: (err, _) => Positioned(
            top: topOffset,
            right: 12,
            child: Material(
              color: Colors.black.withValues(alpha: 0.78),
              borderRadius: BorderRadius.circular(20),
              child: InkWell(
                borderRadius: BorderRadius.circular(20),
                onTap: () => ref.invalidate(pageTranslationProvider(request)),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.refresh_rounded, size: 14, color: Colors.orangeAccent),
                      SizedBox(width: 5),
                      Text(
                        'Gagal, ketuk ulang',
                        style: TextStyle(color: Colors.white, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
