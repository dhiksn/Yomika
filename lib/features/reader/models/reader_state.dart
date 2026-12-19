import '../../../shared/models/chapter.dart';
import '../../../shared/models/chapter_pages.dart';
import 'reader_mode.dart';

/// Immutable snapshot of the Manga Reader UI and playback state.
class ReaderState {
  final Chapter currentChapter;
  final List<Chapter> chapters;
  final ChapterPages? chapterPages;
  final bool isLoading;
  final String? error;

  final ReaderMode readerMode;
  final int currentPageIndex;
  final double scrollProgress;

  final bool showControls;

  final String activeCdn;
  final int activeShinigamiServer;
  final String activeKomikuServer;

  final String? chapterToastText;
  final bool showChapterToast;

  const ReaderState({
    required this.currentChapter,
    required this.chapters,
    this.chapterPages,
    this.isLoading = true,
    this.error,
    this.readerMode = ReaderMode.webtoon,
    this.currentPageIndex = 0,
    this.scrollProgress = 0.0,
    this.showControls = false,
    this.activeCdn = 'cdn1',
    this.activeShinigamiServer = 1,
    this.activeKomikuServer = 'origin',
    this.chapterToastText,
    this.showChapterToast = false,
  });

  int get totalPages => chapterPages?.pages.length ?? 0;

  int get currentChapterIndex {
    final idx = chapters.indexWhere(
      (c) => c.slug == currentChapter.slug || c.chapter == currentChapter.chapter,
    );
    return idx;
  }

  bool get hasPreviousChapter => currentChapterIndex > 0;
  bool get hasNextChapter =>
      currentChapterIndex >= 0 && currentChapterIndex < chapters.length - 1;

  Chapter? get previousChapter =>
      hasPreviousChapter ? chapters[currentChapterIndex - 1] : null;
  Chapter? get nextChapter =>
      hasNextChapter ? chapters[currentChapterIndex + 1] : null;

  ReaderState copyWith({
    Chapter? currentChapter,
    List<Chapter>? chapters,
    ChapterPages? chapterPages,
    bool clearChapterPages = false,
    bool? isLoading,
    String? error,
    bool clearError = false,
    ReaderMode? readerMode,
    int? currentPageIndex,
    double? scrollProgress,
    bool? showControls,
    String? activeCdn,
    int? activeShinigamiServer,
    String? activeKomikuServer,
    String? chapterToastText,
    bool? showChapterToast,
  }) {
    return ReaderState(
      currentChapter: currentChapter ?? this.currentChapter,
      chapters: chapters ?? this.chapters,
      chapterPages: clearChapterPages ? null : (chapterPages ?? this.chapterPages),
      isLoading: isLoading ?? this.isLoading,
      error: clearError ? null : (error ?? this.error),
      readerMode: readerMode ?? this.readerMode,
      currentPageIndex: currentPageIndex ?? this.currentPageIndex,
      scrollProgress: scrollProgress ?? this.scrollProgress,
      showControls: showControls ?? this.showControls,
      activeCdn: activeCdn ?? this.activeCdn,
      activeShinigamiServer: activeShinigamiServer ?? this.activeShinigamiServer,
      activeKomikuServer: activeKomikuServer ?? this.activeKomikuServer,
      chapterToastText: chapterToastText ?? this.chapterToastText,
      showChapterToast: showChapterToast ?? this.showChapterToast,
    );
  }
}
