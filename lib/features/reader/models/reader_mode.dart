import 'package:manga_page_view/manga_page_view.dart';
import '../../../shared/widgets/reader_mode_icons.dart';

/// Four supported reading modes backed by `manga_page_view`.
enum ReaderMode {
  webtoon,
  pagedLtr,
  pagedRtl,
  verticalPager;

  String get storageValue => switch (this) {
        ReaderMode.webtoon => 'webtoon',
        ReaderMode.pagedLtr => 'paged_ltr',
        ReaderMode.pagedRtl => 'paged_rtl',
        ReaderMode.verticalPager => 'vertical_pager',
      };

  String get label => switch (this) {
        ReaderMode.webtoon => 'Webtoon',
        ReaderMode.pagedLtr => 'Kiri ke Kanan',
        ReaderMode.pagedRtl => 'Kanan ke Kiri',
        ReaderMode.verticalPager => 'Vertikal',
      };

  String get subtitle => switch (this) {
        ReaderMode.webtoon => 'Gulir vertikal bersambung',
        ReaderMode.pagedLtr => 'Halaman per halaman (LTR)',
        ReaderMode.pagedRtl => 'Manga tradisional (RTL)',
        ReaderMode.verticalPager => 'Halaman per halaman vertikal',
      };

  ReaderModeIconKind get iconKind => switch (this) {
        ReaderMode.webtoon => ReaderModeIconKind.webtoon,
        ReaderMode.pagedLtr => ReaderModeIconKind.ltr,
        ReaderMode.pagedRtl => ReaderModeIconKind.rtl,
        ReaderMode.verticalPager => ReaderModeIconKind.vertical,
      };

  MangaPageViewMode get engineMode => switch (this) {
        ReaderMode.webtoon => MangaPageViewMode.continuous,
        ReaderMode.pagedLtr ||
        ReaderMode.pagedRtl ||
        ReaderMode.verticalPager =>
          MangaPageViewMode.paged,
      };

  MangaPageViewDirection get engineDirection => switch (this) {
        ReaderMode.webtoon => MangaPageViewDirection.down,
        ReaderMode.pagedLtr => MangaPageViewDirection.right,
        ReaderMode.pagedRtl => MangaPageViewDirection.left,
        ReaderMode.verticalPager => MangaPageViewDirection.down,
      };

  bool get isWebtoon => this == ReaderMode.webtoon;
  bool get isPaged => !isWebtoon;
  bool get isRtl => this == ReaderMode.pagedRtl;

  static ReaderMode fromStorage(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'paged_ltr':
      case 'ltr':
        return ReaderMode.pagedLtr;
      case 'paged_rtl':
      case 'rtl':
        return ReaderMode.pagedRtl;
      case 'vertical_pager':
      case 'vertical':
        return ReaderMode.verticalPager;
      case 'webtoon':
      default:
        return ReaderMode.webtoon;
    }
  }
}
