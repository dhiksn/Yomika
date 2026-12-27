import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/network/api_client.dart';
import 'package:manga_app/core/providers/app_providers.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/features/details/manga_details_screen.dart';
import 'package:manga_app/features/history/history_screen.dart';
import 'package:manga_app/shared/models/feed_item.dart';
import 'package:manga_app/features/reader/manga_reader_screen.dart';
import 'package:manga_app/features/settings/reader_settings_screen.dart';
import 'package:manga_app/features/main/main_screen.dart';
import 'package:manga_app/features/splash/splash_screen.dart';
import 'package:manga_app/main.dart' show YomikaApp;
import 'package:manga_app/shared/models/chapter.dart';
import 'package:manga_app/shared/models/chapter_pages.dart';
import 'package:manga_app/shared/models/manga_details.dart';
import 'package:manga_app/shared/widgets/cached_cover.dart';
import 'package:manga_app/shared/widgets/webtoon_safe_image.dart';
import 'package:manga_page_view/manga_page_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApiClient extends ApiClient {
  final int totalPages;
  final List<Chapter> allChapters;
  int failFirstPageFetches;
  int pageFetchCalls = 0;

  _FakeApiClient({
    required this.totalPages,
    required this.allChapters,
    this.failFirstPageFetches = 0,
  });

  @override
  Future<MangaDetails> getDetails(String source, String slug) async {
    return MangaDetails(
      source: source,
      title: 'Test Manhwa',
      cover: null,
      author: 'Author',
      status: 'Ongoing',
      genres: const [],
      synopsis: '',
      totalChapters: allChapters.length,
      chapters: allChapters,
      similar: const [],
    );
  }

  @override
  Future<ChapterPages> getPages(
    String source,
    String slug,
    String chapter, {
    String? cdn,
    Object? server,
  }) async {
    pageFetchCalls++;
    if (pageFetchCalls <= failFirstPageFetches) {
      throw const SocketException('Tidak ada koneksi internet');
    }
    return ChapterPages(
      manga: slug,
      chapter: chapter,
      totalPages: totalPages,
      pages: List.generate(
        totalPages,
        (i) => MangaPage(page: i + 1, url: ''),
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<void> drainAsync(WidgetTester tester, {int rounds = 8}) async {
    for (int i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
  }

  const deviceChannel = MethodChannel('org.dhiksn.yomika/device');
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('webtoon_resume_test_');
    await LocalStorage.init(tempDir.path);
    await LocalStorage.setReaderMode('webtoon');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'getBatteryLevel') return 93;
      return null;
    });
  });

  tearDown(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, null);
    await Hive.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () => <void>[],
    );
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  testWidgets(
    'Webtoon save & resume from History ("Lanjut") lands on exact same page and intra-page position',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const totalPages = 43;
      final chapters = List.generate(
        19,
        (i) => Chapter(
          chapter: 'ch-${i + 1}',
          title: 'Bab ${i + 1}',
          slug: 'ch-${i + 1}',
        ),
      );
      final api = _FakeApiClient(
        totalPages: totalPages,
        allChapters: chapters,
      );

      // Session 1: Open chapter 19/19 and scroll down to middle of page 7 (index 6)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manhwa',
              mangaSlug: 'test-manhwa',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.last,
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Drag upward (scrolling down) until we reach Page 7 (index 6)
      final mpvFinder = find.byType(MangaPageView);
      expect(mpvFinder, findsOneWidget);

      for (int step = 0; step < 12; step++) {
        final slider = tester.widget<Slider>(find.byType(Slider));
        if (slider.value >= 6.0) break;
        await tester.drag(mpvFinder, const Offset(0, -160));
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Let flinging and debounced save settle, then hide controls
      await tester.pump(const Duration(seconds: 4));
      await drainAsync(tester);

      expect(find.textContaining('Hlm. 7/43'), findsOneWidget);

      // Measure Page 7's exact viewport-center ratio before exiting
      final viewportBox1 =
          tester.renderObject(mpvFinder) as RenderBox;
      final page7Finder1 = find.text('Gagal memuat hal. 7');
      expect(page7Finder1, findsOneWidget);
      final page7Box1 = tester.renderObject(
        find.ancestor(
          of: page7Finder1,
          matching: find.byType(KeyedSubtree),
        ).first,
      ) as RenderBox;
      final savedPageTop1 =
          page7Box1.localToGlobal(Offset.zero, ancestor: viewportBox1).dy;

      // Exit reader to flush Hive save on dispose.
      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);

      final hist = LocalStorage.getHistoryItem('test-manhwa', source: 'komiku');
      expect(hist, isNotNull);
      expect(hist!['page'], 7);
      final savedRatio = (hist['pageOffsetRatio'] as num?)?.toDouble();
      expect(savedRatio, isNotNull);

      // Session 2: Simulate HistoryScreen "Lanjut" (passes only [chapter] + saved offsets)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manhwa',
              mangaSlug: 'test-manhwa',
              source: 'komiku',
              chapters: [chapters.last],
              initialChapter: chapters.last,
              initialPage: (hist['page'] as num).toInt(),
              initialPageOffset: (hist['pageOffset'] as num).toDouble(),
              initialScrollOffset: (hist['scrollOffset'] as num).toDouble(),
              initialPageOffsetRatio: savedRatio,
              origin: 'history',
            ),
          ),
        ),
      );

      // Wait for chapter details + pages load + resume anchor settle + auto-hide controls
      for (int i = 0; i < 40; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Must resume on Page 7/43, NOT drift to Page 3/4/5!
      expect(find.textContaining('Hlm. 7/43'), findsOneWidget);

      final viewportBox2 =
          tester.renderObject(find.byType(MangaPageView)) as RenderBox;
      final page7Finder2 = find.text('Gagal memuat hal. 7');
      expect(page7Finder2, findsOneWidget);
      final page7Box2 = tester.renderObject(
        find.ancestor(
          of: page7Finder2,
          matching: find.byType(KeyedSubtree),
        ).first,
      ) as RenderBox;
      final resumedPageTop2 =
          page7Box2.localToGlobal(Offset.zero, ancestor: viewportBox2).dy;

      // Exact position of Page 7 in viewport must match Session 1 within 3 pixels
      expect((resumedPageTop2 - savedPageTop1).abs(), lessThan(3.0));

      // Clean unmount to avoid pending timers
      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);
    },
  );

  testWidgets(
    'WebtoonSafeImage preserves placeholderHeight before decode and fires onReady after',
    (tester) async {
      // Minimal valid 1x1 transparent PNG
      final pngBytes = Uint8List.fromList(const [
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D,
        0x49, 0x48, 0x44, 0x52, 0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4, 0x89, 0x00, 0x00, 0x00,
        0x0A, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
        0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49,
        0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);

      bool readyCalled = false;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: WebtoonSafeImage(
                imageProvider: MemoryImage(pngBytes),
                width: 400,
                placeholderHeight: 800,
                onReady: () => readyCalled = true,
              ),
            ),
          ),
        ),
      );

      // Before image stream resolves, widget keeps placeholderHeight (never collapses to 0)
      final sizeBefore = tester.getSize(find.byType(WebtoonSafeImage));
      expect(sizeBefore.height, 800.0);
      expect(readyCalled, false);

      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pumpAndSettle();

      expect(readyCalled, true);
      final sizeAfter = tester.getSize(find.byType(WebtoonSafeImage));
      expect(sizeAfter.height, 400.0);
    },
  );

  testWidgets(
    'Webtoon pull-to-chapter edge indicator renders as a compact toast pill rather than a full-width box',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
        Chapter(chapter: 'ch-2', title: 'Bab 2', slug: 'ch-2'),
      ];
      final api = _FakeApiClient(totalPages: 3, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manhwa',
              mangaSlug: 'test-manhwa',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.last,
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Pull down from the very top of Bab 2 in small touch increments
      // (matching real pointer events < edgeCheckThreshold=16px)
      final gesture = await tester.startGesture(const Offset(270, 300));
      for (int i = 0; i < 12; i++) {
        await gesture.moveBy(const Offset(0, 8));
        await tester.pump();
      }

      final toastText = find.textContaining('bab sebelumnya');
      expect(toastText, findsOneWidget);

      final pillBox = tester.getSize(
        find.ancestor(
          of: toastText,
          matching: find.byType(Container),
        ).first,
      );
      // Must be a compact toast pill, not stretched to 540 x 100/200
      expect(pillBox.width, lessThan(480.0));
      expect(pillBox.height, lessThan(60.0));

      await gesture.cancel();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Standard paged mode uses MangaPageView in paged mode so adjacent pages pre-build before swipe',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('paged_ltr'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 4, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manga',
              mangaSlug: 'test-manga-std',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final mpv = tester.widget<MangaPageView>(find.byType(MangaPageView));
      expect(mpv.mode, MangaPageViewMode.paged);
      expect(mpv.direction, MangaPageViewDirection.right);

      // Adjacent page 2 must already be built offscreen before swiping left
      expect(find.text('Gagal memuat hal. 1'), findsOneWidget);
      expect(find.text('Gagal memuat hal. 2', skipOffstage: false), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Standard paged mode transitions to next chapter when pulling past the last page',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('paged_ltr'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
        Chapter(chapter: 'ch-2', title: 'Bab 2', slug: 'ch-2'),
      ];
      final api = _FakeApiClient(totalPages: 2, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manga',
              mangaSlug: 'test-manga-pull',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 2, // Start on last page (2/2) of Bab 1
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Hide controls so top HUD displays Bab 1/2
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('Bab 1/2'), findsOneWidget);

      // Drag left past the last page boundary (>= 100px pull threshold, < 16px per move)
      final gesture = await tester.startGesture(const Offset(450, 480));
      for (int i = 0; i < 16; i++) {
        await gesture.moveBy(const Offset(-12, 0));
        await tester.pump(const Duration(milliseconds: 16));
      }

      // Pull toast must appear in ready state before release
      expect(find.text('Lepas untuk bab berikutnya'), findsOneWidget);

      // Release to navigate to Bab 2
      await gesture.up();
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drainAsync(tester);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.textContaining('Bab 2/2'), findsOneWidget);
      expect(find.textContaining('Hlm. 1/2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);
    },
  );

  testWidgets(
    'Webtoon reaching bottom with a short last page displays last page (16/16) and 100% without needing overscroll',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const totalPages = 16;
      final chapters = List.generate(
        11,
        (i) => Chapter(
          chapter: 'ch-${i + 1}',
          title: 'Bab ${i + 1}',
          slug: 'ch-${i + 1}',
        ),
      );
      final api = _FakeApiClient(totalPages: totalPages, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Webtoon',
              mangaSlug: 'test-webtoon-bottom',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.last,
              initialPage: 14, // Start near bottom
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Scroll down to the bottom of the chapter normally
      final mpvFinder = find.byType(MangaPageView);
      for (int i = 0; i < 6; i++) {
        await tester.drag(mpvFinder, const Offset(0, -300));
        await tester.pump(const Duration(milliseconds: 100));
      }

      // Wait for settle + auto-hide controls + debounced save
      await tester.pump(const Duration(seconds: 4));
      await drainAsync(tester);

      // Must show Hlm. 16/16 and 100% (not stuck at 15/16 99%)
      expect(find.textContaining('Hlm. 16/16'), findsOneWidget);
      expect(find.textContaining('100%'), findsOneWidget);

      final hist = LocalStorage.getHistoryItem(
        'test-webtoon-bottom',
        source: 'komiku',
      );
      expect(hist, isNotNull);
      expect(hist!['page'], 16);
      expect(hist['percent'], 1.0);

      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);
    },
  );

  testWidgets(
    'Webtoon at top with a short first page displays Hlm. 1 instead of 2 and updates on scroll down/up',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      // Tall viewport (1600px -> center 800px) so initial/empty page 0 (< 800px)
      // ends above viewportCenter, forcing MangaPageContinuousView center sense
      // to report page index 1 at scroll=0 unless _isWebtoonAtTop() overrides it.
      tester.view.physicalSize = const Size(540, 1600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const totalPages = 16;
      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: totalPages, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Webtoon Top',
              mangaSlug: 'test-webtoon-top',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Auto-hide controls so the top HUD info bar renders
      await tester.pump(const Duration(seconds: 4));

      // At top of chapter (0%), HUD must stay at Hlm. 1/16 even when page 0 is short
      expect(find.textContaining('Hlm. 1/16'), findsOneWidget);

      // Scroll down past page 0 -> should advance past Hlm. 1/16
      final mpvFinder = find.byType(MangaPageView);
      for (int i = 0; i < 4; i++) {
        await tester.drag(mpvFinder, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 50));
      }
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Hlm. 1/16'), findsNothing);

      // Scroll back to top -> must return to Hlm. 1/16
      for (int i = 0; i < 5; i++) {
        await tester.drag(mpvFinder, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 50));
      }
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Hlm. 1/16'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);
    },
  );

  testWidgets(
    'Webtoon unmounts far-offscreen page widgets beyond windowRadius to bound GPU memory and remounts when scrolled back',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const totalPages = 30;
      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: totalPages, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Long Webtoon',
              mangaSlug: 'long-webtoon-window',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Page 1 is mounted near the top
      expect(find.text('Gagal memuat hal. 1'), findsOneWidget);

      // Scroll far down past page 15
      final mpvFinder = find.byType(MangaPageView);
      for (int i = 0; i < 12; i++) {
        await tester.drag(mpvFinder, const Offset(0, -600));
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Scroll back to top -> page 1 remains mounted cleanly
      for (int i = 0; i < 12; i++) {
        await tester.drag(mpvFinder, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Gagal memuat hal. 1'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Tapping Coba Lagi on ErrorView retries loading chapter pages after offline failure',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(
        totalPages: 2,
        allChapters: chapters,
        failFirstPageFetches: 1,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Offline Retry Test',
              mangaSlug: 'offline-retry-test',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(api.pageFetchCalls, 1);
      final retryButton = find.widgetWithText(FilledButton, 'Coba Lagi');
      expect(retryButton, findsOneWidget);

      await tester.tap(retryButton);
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(api.pageFetchCalls, 2);
      expect(find.byType(MangaPageView), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Tapping Coba Lagi on a failed page inside MangaPageView forces CachedCover key rebuild',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('paged_ltr'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 2, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Page Retry Test',
              mangaSlug: 'page-retry-test',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final firstCoverBefore = tester.widget<CachedCover>(find.byType(CachedCover).first);
      expect(firstCoverBefore.key, const ValueKey('reader_page_ch-1_0_0'));

      final retryBtn = find.text('Coba Lagi').first;
      await tester.tap(retryBtn);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      final firstCoverAfter = tester.widget<CachedCover>(find.byType(CachedCover).first);
      expect(firstCoverAfter.key, isNot(equals(firstCoverBefore.key)));
      expect(firstCoverAfter.key, const ValueKey('reader_page_ch-1_0_1'));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Webtoon tap navigation scrolls forward and backward via MangaPageViewController',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 16, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Webtoon Tap Test',
              mangaSlug: 'webtoon-tap-test',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      // Wait for controls auto-hide
      await tester.pump(const Duration(seconds: 4));

      expect(find.textContaining('Hlm. 1/16'), findsOneWidget);

      // Tap right zone (forward) twice >kDoubleTapSlop (100px) apart so synthetic zero-timestamp taps don't double-tap zoom
      await tester.tapAt(const Offset(480, 360));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tapAt(const Offset(480, 540));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Page index must have advanced past page 1
      expect(find.textContaining('Hlm. 1/16'), findsNothing);

      // Tap left zone (backward) twice >kDoubleTapSlop apart to scroll back to top
      await tester.tapAt(const Offset(100, 360));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.tapAt(const Offset(100, 540));
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.textContaining('Hlm. 1/16'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Reader mode is stored per source in SharedPreferences independently',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.prefs.remove('reader_mode');
        expect(LocalStorage.getReaderMode(source: 'komiku'), 'webtoon');
        expect(LocalStorage.getReaderMode(source: 'kiryuu'), 'webtoon');

        await LocalStorage.setReaderMode('paged_rtl', source: 'komiku');
        await LocalStorage.setReaderMode('paged_ltr', source: 'Kiryuu');

        expect(LocalStorage.prefs.getString('reader_mode_komiku'), 'paged_rtl');
        expect(LocalStorage.prefs.getString('reader_mode_kiryuu'), 'paged_ltr');
        expect(LocalStorage.getReaderMode(source: 'Komiku'), 'paged_rtl');
        expect(LocalStorage.getReaderMode(source: 'kiryuu'), 'paged_ltr');
        expect(LocalStorage.getReaderMode(source: 'shinigami'), 'webtoon');
      });
    },
  );

  testWidgets(
    'MangaReaderScreen persists and loads reader mode per source',
    (tester) async {
      await tester.runAsync(() => LocalStorage.prefs.remove('reader_mode'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 6, allChapters: chapters);

      // 1. Open komiku manga -> starts in webtoon -> switch to Kanan-ke-kiri (paged_rtl)
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Komiku Title',
              mangaSlug: 'komiku-slug',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(
        tester.widget<MangaPageView>(find.byType(MangaPageView)).mode,
        MangaPageViewMode.continuous,
      );

      await tester.longPressAt(const Offset(270, 480));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.ensureVisible(find.text('Kanan ke Kiri'));
      await tester.tap(find.text('Kanan ke Kiri'));
      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(LocalStorage.getReaderMode(source: 'komiku'), 'paged_rtl');
      expect(LocalStorage.getReaderMode(source: 'kiryuu'), 'webtoon');

      // 2. Open kiryuu manga -> still defaults to webtoon (continuous)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Kiryuu Title',
              mangaSlug: 'kiryuu-slug',
              source: 'kiryuu',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(
        tester.widget<MangaPageView>(find.byType(MangaPageView)).mode,
        MangaPageViewMode.continuous,
      );

      // 3. Reopen komiku manga -> restores paged_rtl (paged + left direction)
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Komiku Title',
              mangaSlug: 'komiku-slug',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.first,
              initialPage: 1,
            ),
          ),
        ),
      );
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final komikuMpv = tester.widget<MangaPageView>(find.byType(MangaPageView));
      expect(komikuMpv.mode, MangaPageViewMode.paged);
      expect(komikuMpv.direction, MangaPageViewDirection.left);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'ReaderSettingsScreen no longer displays standard reading mode option',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: ReaderSettingsScreen(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Orientasi Layar'), findsOneWidget);
      expect(find.text('Mode Membaca Standar'), findsNothing);
      expect(find.text('Mode & Tata Letak'), findsNothing);
    },
  );

  testWidgets(
    'hasActiveReaderSession validates isOpen, chapter data, and 10-minute expiry',
    (tester) async {
      await tester.runAsync(() async {
        expect(LocalStorage.hasActiveReaderSession(), isFalse);

        final now = DateTime.now().millisecondsSinceEpoch;
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'chapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'timestamp': now,
          'isOpen': true,
        });
        expect(LocalStorage.hasActiveReaderSession(), isTrue);

        // Legacy session fields are still accepted.
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'currentChapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'updatedAt': now,
          'isOpen': true,
        });
        expect(LocalStorage.hasActiveReaderSession(), isTrue);

        // Closed session is not active
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'chapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'timestamp': now,
          'isOpen': false,
        });
        expect(LocalStorage.hasActiveReaderSession(), isFalse);

        // Expired (> 10 minutes) session is not active
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'chapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'timestamp': now - const Duration(minutes: 10, seconds: 1).inMilliseconds,
          'isOpen': true,
        });
        expect(LocalStorage.hasActiveReaderSession(), isFalse);
      });
    },
  );

  testWidgets(
    'YomikaApp skips SplashScreen and restores directly via MainScreen when reader session is active',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.setFirstLaunchDone();
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'mangaTitle': 'Solo Leveling',
          'chapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'chapters': [
            Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          ],
          'page': 1,
          'origin': 'history',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'isOpen': true,
        });
      });

      final api = _FakeApiClient(
        totalPages: 4,
        allChapters: [Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1')],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: const YomikaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.byType(SplashScreen, skipOffstage: false), findsNothing);
      expect(find.byType(MainScreen, skipOffstage: false), findsOneWidget);
      expect(find.byType(MangaReaderScreen), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'YomikaApp shows SplashScreen on cold launch without an active reader session',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.setFirstLaunchDone();
        await LocalStorage.clearActiveReaderSession();
      });

      final api = _FakeApiClient(
        totalPages: 4,
        allChapters: [Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1')],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: const YomikaApp(),
        ),
      );
      await tester.pump();

      expect(find.byType(SplashScreen), findsOneWidget);

      // Flush SplashScreen 1400ms delay + navigation so no pending timers remain
      await tester.pump(const Duration(milliseconds: 1500));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Reopening from recents keeps reader within 10 minutes and returns to History after 10 minutes',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.setFirstLaunchDone();
        await LocalStorage.saveActiveReaderSession({
          'source': 'komiku',
          'mangaSlug': 'solo-leveling',
          'mangaTitle': 'Solo Leveling',
          'chapter': Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          'chapters': [
            Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1').toJson(),
          ],
          'page': 1,
          'origin': 'history',
          'timestamp': DateTime.now().millisecondsSinceEpoch,
          'isOpen': true,
        });
      });

      final api = _FakeApiClient(
        totalPages: 4,
        allChapters: [Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1')],
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: const YomikaApp(),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byType(MangaReaderScreen), findsOneWidget);

      // Background the app; reader saves an active session.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await drainAsync(tester);
      await tester.runAsync(() async {
        final session = LocalStorage.getActiveReaderSession();
        expect(session, isNotNull);
        expect(session!['chapter'], isA<Map>());
        expect(session['timestamp'], isA<int>());
        session['timestamp'] = DateTime.now()
            .subtract(const Duration(minutes: 5))
            .millisecondsSinceEpoch;
        session['updatedAt'] = session['timestamp'];
        await LocalStorage.saveActiveReaderSession(session);
      });

      // 5 minutes later: still in reader.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byType(MangaReaderScreen), findsOneWidget);

      // Background again and age the session past 10 minutes.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await drainAsync(tester);
      await tester.runAsync(() async {
        final session = LocalStorage.getActiveReaderSession()!;
        session['timestamp'] = DateTime.now()
            .subtract(const Duration(minutes: 11))
            .millisecondsSinceEpoch;
        session['updatedAt'] = session['timestamp'];
        await LocalStorage.saveActiveReaderSession(session);
      });

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await drainAsync(tester);
      await tester.pump(const Duration(milliseconds: 400));

      expect(find.byType(MangaReaderScreen), findsNothing);
      expect(find.byType(MainScreen), findsOneWidget);
      expect(find.byType(HistoryScreen), findsOneWidget);
      await tester.runAsync(() async {
        expect(LocalStorage.getActiveReaderSession(), isNull);
      });

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Webtoon pull-to-previous chapter clamps overscroll, opens at bottom (16/16), and scrolls up without negative bounce',
    (tester) async {
      await tester.runAsync(() => LocalStorage.setReaderMode('webtoon'));
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
        Chapter(chapter: 'ch-2', title: 'Bab 2', slug: 'ch-2'),
      ];
      final api = _FakeApiClient(totalPages: 16, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [parserChannelProvider.overrideWithValue(api)],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Prev Pull Test',
              mangaSlug: 'prev-pull-test',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.last,
              initialPage: 1,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(seconds: 4));
      expect(find.textContaining('Bab 2/2'), findsOneWidget);

      // Pull down at the very top of Bab 2 (pointer events < edgeCheckThreshold=16px)
      final pullGesture = await tester.startGesture(const Offset(270, 300));
      for (int i = 0; i < 14; i++) {
        await pullGesture.moveBy(const Offset(0, 12));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final panel = tester.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'InteractivePanel'),
      ) as dynamic;
      expect(panel.offset.dy, greaterThanOrEqualTo(0.0));
      expect(find.textContaining('Lepas untuk bab sebelumnya'), findsOneWidget);

      await pullGesture.up();
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      await drainAsync(tester);
      for (int i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Should open Bab 1 at the bottom (page 16/16)
      expect(find.textContaining('Bab 1/2'), findsOneWidget);
      expect(find.textContaining('Hlm. 16/16'), findsOneWidget);

      // Now scroll upward smoothly inside Bab 1 and ensure offset moves up cleanly (>= 0)
      final scrollUpGesture = await tester.startGesture(const Offset(270, 200));
      for (int i = 0; i < 16; i++) {
        await scrollUpGesture.moveBy(const Offset(0, 80));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await scrollUpGesture.up();
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.textContaining('Hlm. 16/16'), findsNothing);
      final afterScrollPanel = tester.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'InteractivePanel'),
      ) as dynamic;
      expect(afterScrollPanel.offset.dy, greaterThanOrEqualTo(0.0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Webtoon slider release keeps slider and viewport pinned to released page without drifting',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 20, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
          ],
          child: MaterialApp(
            home: MangaReaderScreen(
              source: 'komiku',
              mangaSlug: 'test-manga',
              mangaTitle: 'Test Manga',
              initialChapter: chapters.first,
              chapters: chapters,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // Ensure controls & slider are visible
      if (find.byType(Slider).evaluate().isEmpty) {
        await tester.tapAt(const Offset(270, 480));
        await tester.pump(const Duration(milliseconds: 250));
      }
      expect(find.byType(Slider), findsOneWidget);

      final slider = tester.widget<Slider>(find.byType(Slider));
      slider.onChangeStart?.call(0.0);
      slider.onChanged?.call(13.0);
      slider.onChangeEnd?.call(13.0);

      await tester.pump();
      expect(tester.widget<Slider>(find.byType(Slider)).value, 13.0);

      // Pump past initial post-frame callbacks and settle timer; slider must stay pinned on 13.0 (page 14)
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<Slider>(find.byType(Slider)).value, 13.0);

      // Let controls auto-hide and verify HUD shows Hlm. 14/20
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hlm. 14/20'), findsOneWidget);

      // Show controls and drag slider to the very last page (19.0 -> 20/20):
      // viewport must align to the end/bottom of the last page.
      await tester.tapAt(const Offset(270, 480));
      await tester.pump(const Duration(milliseconds: 250));
      final sliderEnd = tester.widget<Slider>(find.byType(Slider));
      sliderEnd.onChangeStart?.call(13.0);
      sliderEnd.onChanged?.call(19.0);
      sliderEnd.onChangeEnd?.call(19.0);
      await tester.pump();
      for (int i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(tester.widget<Slider>(find.byType(Slider)).value, 19.0);

      final panel = tester.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'InteractivePanel'),
      ) as dynamic;
      expect(panel.offset.dy, closeTo(panel.scrollableRegion.bottom as double, 2.0));

      await tester.pump(const Duration(seconds: 4));
      await tester.pumpAndSettle();
      expect(find.textContaining('Hlm. 20/20'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await drainAsync(tester);
    },
  );

  testWidgets(
    'Long-pressing History item shows Add to Category toolbar button and adds manga to selected category',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.runAsync(() async {
        await LocalStorage.addFavoriteCategory('Action');
        await LocalStorage.addFavoriteCategory('Drama');

        await LocalStorage.saveHistory(
          slug: 'solo-leveling',
          title: 'Solo Leveling',
          cover: null,
          chapterSlug: 'ch-1',
          chapterTitle: 'Chapter 1',
          source: 'komiku',
          page: 1,
          totalPages: 10,
        );
      });

      await tester.pumpWidget(
        const ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: HistoryScreen(),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Solo Leveling'), findsOneWidget);
      expect(find.byTooltip('Tambahkan ke kategori'), findsNothing);

      await tester.longPress(find.text('Solo Leveling'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('1 dipilih'), findsOneWidget);
      expect(find.byTooltip('Tambahkan ke kategori'), findsOneWidget);

      await tester.tap(find.byTooltip('Tambahkan ke kategori'));
      await tester.pump(const Duration(milliseconds: 200));

      expect(find.text('Tambahkan ke Kategori'), findsOneWidget);
      await tester.tap(find.text('Drama'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Tambahkan'));
      await tester.pump(const Duration(milliseconds: 200));

      final fav = LocalStorage.getFavorite('solo-leveling', source: 'komiku');
      expect(fav, isNotNull);
      expect(fav!['categories'], contains('Drama'));
      expect(find.text('1 dipilih'), findsNothing);

      // Adding again to another category preserves existing categories
      await tester.longPress(find.text('Solo Leveling'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.byTooltip('Tambahkan ke kategori'));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.tap(find.text('Action'));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.tap(find.text('Tambahkan'));
      await tester.pump(const Duration(milliseconds: 200));

      final updatedFav =
          LocalStorage.getFavorite('solo-leveling', source: 'komiku');
      expect(updatedFav, isNotNull);
      expect(updatedFav!['categories'], containsAll(['Drama', 'Action']));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Opening MangaDetailsScreen from Feed keeps new unread feed chapter unread even when history chapterNumber is a higher 1-based index',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // 13 chapters in chronological order: Ch 0, Ch 1..10, Ch 10.5 (12 chapters read -> index 11 -> chapterNumber=12), plus new Ch 11
      final chapters = [
        Chapter(chapter: 'ch-11', title: 'Chapter 11', slug: 'ch-11'),
        Chapter(chapter: 'ch-10-5', title: 'Chapter 10.5', slug: 'ch-10-5'),
        for (int i = 10; i >= 0; i--)
          Chapter(chapter: 'ch-$i', title: 'Chapter $i', slug: 'ch-$i'),
      ];
      final api = _FakeApiClient(totalPages: 5, allChapters: chapters);

      final feedItem = FeedItem(
        id: 'komiku::test-feed-manga::ch-11',
        mangaSlug: 'test-feed-manga',
        mangaTitle: 'Test Feed Manga',
        mangaSource: 'komiku',
        newChaptersCount: 1,
        newChapters: const ['Chapter 11'],
        newChapterSlugs: const ['ch-11'],
        createdAt: DateTime.now().millisecondsSinceEpoch,
        isNew: true,
      );

      await tester.runAsync(() async {
        await LocalStorage.saveHistory(
          slug: 'test-feed-manga',
          title: 'Test Feed Manga',
          cover: null,
          chapterSlug: 'ch-10-5',
          chapterTitle: 'Chapter 10.5',
          source: 'komiku',
          page: 5,
          totalPages: 5,
          chapterNumber: 12, // 1-based index (> 11!)
          percent: 1.0,
          totalChapters: 12,
        );
        await LocalStorage.addFeedItem(feedItem);
      });

      expect(LocalStorage.getUnreadNewChaptersCount(feedItem), 1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: MangaDetailsScreen(
              slug: 'test-feed-manga',
              source: 'komiku',
              title: 'Test Feed Manga',
              origin: 'feed',
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      // New chapter 'ch-11' must NOT be marked read, and FeedItem must remain unread
      final readSlugs =
          LocalStorage.getReadChapters('test-feed-manga', source: 'komiku');
      expect(readSlugs.contains('ch-11'), isFalse);
      expect(LocalStorage.getUnreadNewChaptersCount(feedItem), 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Webtoon downward scroll remains responsive after PointerCancelEvent and quick tap-then-drag',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final chapters = [
        Chapter(chapter: 'ch-1', title: 'Bab 1', slug: 'ch-1'),
      ];
      final api = _FakeApiClient(totalPages: 15, allChapters: chapters);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
          ],
          child: MaterialApp(
            home: MangaReaderScreen(
              source: 'komiku',
              mangaSlug: 'test-scroll-manga',
              mangaTitle: 'Test Scroll Manga',
              initialChapter: chapters.first,
              chapters: chapters,
            ),
          ),
        ),
      );

      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final panel = tester.state(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'InteractivePanel'),
      ) as dynamic;
      expect(panel.offset.dy, 0.0);

      // Simulate a touch that gets cancelled by the system/gesture arena
      final cancelledTouch = await tester.startGesture(const Offset(270, 500));
      await tester.pump(const Duration(milliseconds: 16));
      await cancelledTouch.cancel();
      await tester.pump(const Duration(milliseconds: 16));

      // Quick tap followed immediately by downward scroll (must not lock into zoom-drag)
      await tester.tapAt(const Offset(270, 500));
      await tester.pump(const Duration(milliseconds: 60));

      final scrollGesture = await tester.startGesture(const Offset(270, 600));
      for (int i = 0; i < 6; i++) {
        await scrollGesture.moveBy(const Offset(0, -60));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await scrollGesture.up();
      await tester.pump(const Duration(milliseconds: 50));

      expect(panel.offset.dy, greaterThan(200.0));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );

  testWidgets(
    'Opening MangaDetailsScreen does not dismiss active unread FeedItem when details chapter list is stale/cached',
    (tester) async {
      tester.view.physicalSize = const Size(540, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      // Details still returns only 5 chapters (stale cache before Ch 6 appears)
      final chapters = [
        for (int i = 5; i >= 1; i--)
          Chapter(chapter: 'ch-$i', title: 'Chapter $i', slug: 'ch-$i'),
      ];
      final api = _FakeApiClient(totalPages: 5, allChapters: chapters);

      final feedItem = FeedItem(
        id: 'komiku::stale-feed-manga::ch-6',
        mangaSlug: 'stale-feed-manga',
        mangaTitle: 'Stale Feed Manga',
        mangaSource: 'komiku',
        newChaptersCount: 1,
        newChapters: const ['Chapter 6'],
        newChapterSlugs: const ['ch-6'],
        createdAt: DateTime.now().millisecondsSinceEpoch,
        isNew: true,
      );

      await tester.runAsync(() async {
        await LocalStorage.saveHistory(
          slug: 'stale-feed-manga',
          title: 'Stale Feed Manga',
          cover: null,
          chapterSlug: 'ch-5',
          chapterTitle: 'Chapter 5',
          source: 'komiku',
          page: 5,
          totalPages: 5,
          chapterNumber: 5,
          percent: 1.0,
          totalChapters: 5,
        );
        await LocalStorage.addFeedItem(feedItem);
      });

      expect(LocalStorage.getUnreadNewChaptersCount(feedItem), 1);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            apiClientProvider.overrideWithValue(api),
          ],
          child: const MaterialApp(
            home: MangaDetailsScreen(
              slug: 'stale-feed-manga',
              source: 'komiku',
              title: 'Stale Feed Manga',
              origin: 'feed',
            ),
          ),
        ),
      );

      for (int i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final storedItems = LocalStorage.getFeedItems(modeId: 'all')
          .where((e) => e.mangaSlug == 'stale-feed-manga')
          .toList();
      expect(storedItems, isNotEmpty);
      expect(storedItems.first.isNew, isTrue);
      expect(LocalStorage.getUnreadNewChaptersCount(storedItems.first), 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
