import 'package:material_ui/material_ui.dart';
import '../../../shared/models/chapter.dart';
import '../../../shared/widgets/predictive_back_bottom_sheet.dart';

/// Modern Chapter List Bottom Sheet that displays preloaded chapters
/// without making redundant API calls and auto-scrolls to the active chapter.
class ReaderChapterListSheet extends StatefulWidget {
  final List<Chapter> chapters;
  final Chapter currentChapter;
  final ValueChanged<Chapter> onSelectChapter;

  const ReaderChapterListSheet({
    super.key,
    required this.chapters,
    required this.currentChapter,
    required this.onSelectChapter,
  });

  static Future<void> show(
    BuildContext context, {
    required List<Chapter> chapters,
    required Chapter currentChapter,
    required ValueChanged<Chapter> onSelectChapter,
  }) {
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ReaderChapterListSheet(
        chapters: chapters,
        currentChapter: currentChapter,
        onSelectChapter: onSelectChapter,
      ),
    );
  }

  @override
  State<ReaderChapterListSheet> createState() => _ReaderChapterListSheetState();
}

class _ReaderChapterListSheetState extends State<ReaderChapterListSheet> {
  static const double _itemExtent = 60.0;
  late final ScrollController _scrollController;
  late final List<Chapter> _orderedChapters;
  late final int _activeIndex;
  double? _sheetHeight;

  @override
  void initState() {
    super.initState();
    _orderedChapters = Chapter.sortChronological(widget.chapters);
    _activeIndex = _orderedChapters.indexWhere(
      (c) =>
          c.slug == widget.currentChapter.slug ||
          c.chapter == widget.currentChapter.chapter,
    );
    final initialOffset =
        _activeIndex > 2 ? (_activeIndex - 2) * _itemExtent : 0.0;
    _scrollController = ScrollController(initialScrollOffset: initialOffset);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sheetHeight ??= MediaQuery.sizeOf(context).height * 0.72;
  }

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final maxHeight = _sheetHeight ?? MediaQuery.sizeOf(context).height * 0.72;

    return PredictiveBackBottomSheet(
      child: Material(
        color: const Color(0xFF15181F),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: maxHeight,
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 38,
                height: 4,
                decoration: BoxDecoration(
                  color: Colors.white24,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.menu_book_rounded,
                      color: Colors.white,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Daftar Bab (${_orderedChapters.length})',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16.5,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Colors.white70),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1, color: Colors.white12),
              Expanded(
                child: ListView.builder(
                  controller: _scrollController,
                  physics: const ClampingScrollPhysics(),
                  itemCount: _orderedChapters.length,
                  itemExtent: _itemExtent,
                  itemBuilder: (context, index) {
                    final ch = _orderedChapters[index];
                    final isActive = index == _activeIndex;
                    final subtitle = ch.chapterSubtitle;

                    return Material(
                      color: isActive
                          ? theme.colorScheme.primary.withValues(alpha: 0.16)
                          : Colors.transparent,
                      child: InkWell(
                        onTap: () {
                          Navigator.pop(context);
                          if (!isActive) {
                            widget.onSelectChapter(ch);
                          }
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 20),
                          child: Row(
                            children: [
                              Container(
                                width: 34,
                                height: 34,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: isActive
                                      ? theme.colorScheme.primary
                                      : Colors.white.withValues(alpha: 0.07),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '${index + 1}',
                                  style: TextStyle(
                                    color: isActive
                                        ? theme.colorScheme.onPrimary
                                        : Colors.white70,
                                    fontSize: 12,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      ch.title.isNotEmpty
                                          ? ch.title
                                          : 'Chapter ${ch.chapter}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: isActive
                                            ? theme.colorScheme.primary
                                            : Colors.white,
                                        fontSize: 14,
                                        fontWeight: isActive
                                            ? FontWeight.w700
                                            : FontWeight.w500,
                                      ),
                                    ),
                                    if (subtitle != null && subtitle.isNotEmpty)
                                      Text(
                                        subtitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white54,
                                          fontSize: 11.5,
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                              if (isActive)
                                Icon(
                                  Icons.play_arrow_rounded,
                                  color: theme.colorScheme.primary,
                                  size: 20,
                                ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
