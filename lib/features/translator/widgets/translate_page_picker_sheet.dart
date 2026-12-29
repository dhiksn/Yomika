import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/network/parser_channel.dart';
import '../../../shared/models/chapter_pages.dart';
import '../../../shared/widgets/cached_cover.dart';
import '../providers/translator_settings_provider.dart';
import '../services/manga_translator_engine.dart';

/// Bottom sheet allowing the user to pick specific manga pages (or just the
/// current page) to translate in the reader.
class TranslatePagePickerSheet extends ConsumerStatefulWidget {
  final String chapterSlug;
  final String source;
  final String? chapterReferer;
  final List<MangaPage> pages;
  final int currentPageIndex;

  const TranslatePagePickerSheet({
    super.key,
    required this.chapterSlug,
    required this.source,
    this.chapterReferer,
    required this.pages,
    required this.currentPageIndex,
  });

  static Future<void> show(
    BuildContext context, {
    required String chapterSlug,
    required String source,
    String? chapterReferer,
    required List<MangaPage> pages,
    required int currentPageIndex,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => TranslatePagePickerSheet(
        chapterSlug: chapterSlug,
        source: source,
        chapterReferer: chapterReferer,
        pages: pages,
        currentPageIndex: currentPageIndex,
      ),
    );
  }

  @override
  ConsumerState<TranslatePagePickerSheet> createState() =>
      _TranslatePagePickerSheetState();
}

class _TranslatePagePickerSheetState
    extends ConsumerState<TranslatePagePickerSheet> {
  late Set<String> _selectedKeys;

  String _pageKey(MangaPage page) => '${widget.chapterSlug}_p${page.page}';

  @override
  void initState() {
    super.initState();
    final existing = ref.read(selectedTranslatePagesProvider);
    final chapterKeys = widget.pages.map(_pageKey).toSet();
    _selectedKeys = existing.intersection(chapterKeys);
    if (_selectedKeys.isEmpty &&
        widget.currentPageIndex >= 0 &&
        widget.currentPageIndex < widget.pages.length) {
      _selectedKeys.add(_pageKey(widget.pages[widget.currentPageIndex]));
    }
  }

  void _applySelection(Set<String> keysForChapter) {
    final allExisting = Set<String>.from(ref.read(selectedTranslatePagesProvider));
    final chapterKeys = widget.pages.map(_pageKey).toSet();
    allExisting.removeAll(chapterKeys);
    allExisting.addAll(keysForChapter);
    // Nonaktifkan auto-translate global saat memilih halaman secara manual
    // agar hanya halaman yang dicentang saja yang diterjemahkan.
    ref.read(autoTranslateEnabledProvider.notifier).setEnabled(false);
    if (keysForChapter.isEmpty) {
      for (final k in chapterKeys) {
        MangaTranslatorEngine.cancelPage(k);
      }
    }
    ref.read(selectedTranslatePagesProvider.notifier).setPages(allExisting);
    if (keysForChapter.isNotEmpty) {
      ref.read(translationModeProvider.notifier).setMode('translated');
    }
    Navigator.of(context).pop();
  }

  Widget _buildThumbnail(MangaPage page, ThemeData theme) {
    final primaryUrl =
        page.url.trim().isNotEmpty ? page.url : (page.directUrl ?? '');
    if (primaryUrl.isEmpty) {
      return Container(
        color: theme.colorScheme.surfaceContainerHigh,
        child: const Icon(Icons.image_not_supported_outlined, size: 22),
      );
    }
    if (ParserChannel.hasScrambleParam(primaryUrl)) {
      final cachedPath = ParserChannel.getCachedDescrambledPath(primaryUrl);
      if (cachedPath != null && cachedPath.isNotEmpty) {
        return Image.file(
          File(cachedPath),
          fit: BoxFit.cover,
          cacheWidth: 220,
          filterQuality: FilterQuality.low,
        );
      }
      return Container(
        color: theme.colorScheme.surfaceContainerHigh,
        child: const Center(
          child: Icon(Icons.image_outlined, size: 22, color: Colors.white54),
        ),
      );
    }
    final headers =
        (widget.chapterReferer != null && widget.chapterReferer!.isNotEmpty)
            ? {'Referer': widget.chapterReferer!}
            : null;
    return CachedCover(
      imageUrl: primaryUrl,
      source: widget.source,
      extraHeaders: headers,
      fit: BoxFit.cover,
      memCacheWidth: 220,
      fadeInDuration: Duration.zero,
      fadeOutDuration: Duration.zero,
      filterQuality: FilterQuality.low,
      placeholder: (_, _) => Container(
        color: theme.colorScheme.surfaceContainerHigh,
      ),
      errorWidget: (_, _, _) => Container(
        color: theme.colorScheme.surfaceContainerHigh,
        child: const Icon(Icons.broken_image_outlined, size: 20),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final allSelected =
        widget.pages.isNotEmpty && _selectedKeys.length == widget.pages.length;
    final currentPage = (widget.currentPageIndex >= 0 &&
            widget.currentPageIndex < widget.pages.length)
        ? widget.pages[widget.currentPageIndex]
        : null;

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.72,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
              child: Row(
                children: [
                  Icon(Icons.translate_rounded, color: scheme.primary, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Pilih Halaman Translate',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        if (allSelected) {
                          _selectedKeys.clear();
                        } else {
                          _selectedKeys = widget.pages.map(_pageKey).toSet();
                        }
                      });
                    },
                    child: Text(allSelected ? 'Batal Semua' : 'Pilih Semua'),
                  ),
                ],
              ),
            ),
            if (currentPage != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                child: OutlinedButton.icon(
                  onPressed: () {
                    final key = _pageKey(currentPage);
                    ref
                        .read(autoTranslateEnabledProvider.notifier)
                        .setEnabled(false);
                    ref
                        .read(selectedTranslatePagesProvider.notifier)
                        .setPages({key});
                    ref
                        .read(translationModeProvider.notifier)
                        .setMode('translated');
                    Navigator.of(context).pop();
                  },
                  icon: const Icon(Icons.play_arrow_rounded, size: 20),
                  label: Text(
                    'Translate Halaman Ini Saja (Hal ${currentPage.page})',
                  ),
                ),
              ),
            Expanded(
              child: GridView.builder(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  mainAxisSpacing: 10,
                  crossAxisSpacing: 10,
                  childAspectRatio: 0.72,
                ),
                itemCount: widget.pages.length,
                itemBuilder: (context, index) {
                  final page = widget.pages[index];
                  final key = _pageKey(page);
                  final isSelected = _selectedKeys.contains(key);
                  final isCurrent = index == widget.currentPageIndex;

                  return GestureDetector(
                    onTap: () {
                      setState(() {
                        if (isSelected) {
                          _selectedKeys.remove(key);
                        } else {
                          _selectedKeys.add(key);
                        }
                      });
                    },
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          _buildThumbnail(page, theme),
                          Positioned.fill(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: isSelected
                                      ? scheme.primary
                                      : (isCurrent
                                          ? Colors.white70
                                          : Colors.white24),
                                  width: isSelected ? 2.5 : 1,
                                ),
                                color: isSelected
                                    ? scheme.primary.withValues(alpha: 0.22)
                                    : Colors.transparent,
                              ),
                            ),
                          ),
                          Positioned(
                            top: 6,
                            right: 6,
                            child: Container(
                              width: 24,
                              height: 24,
                              decoration: BoxDecoration(
                                color: isSelected
                                    ? scheme.primary
                                    : Colors.black.withValues(alpha: 0.55),
                                shape: BoxShape.circle,
                                border: Border.all(
                                  color: Colors.white70,
                                  width: 1.2,
                                ),
                              ),
                              child: isSelected
                                  ? Icon(
                                      Icons.check_rounded,
                                      size: 15,
                                      color: scheme.onPrimary,
                                    )
                                  : null,
                            ),
                          ),
                          Positioned(
                            left: 6,
                            bottom: 6,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.black.withValues(alpha: 0.72),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                isCurrent
                                    ? 'Hal ${page.page} • Ini'
                                    : 'Hal ${page.page}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
              child: Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _applySelection(<String>{}),
                      child: const Text('Hapus Pilihan'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () => _applySelection(_selectedKeys),
                      icon: const Icon(Icons.play_arrow_rounded, size: 20),
                      label: Text(
                        _selectedKeys.isEmpty
                            ? 'Terapkan'
                            : 'Translate (${_selectedKeys.length})',
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
