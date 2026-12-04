import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/network/api_client.dart';
import 'package:manga_app/core/providers/app_providers.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/features/reader/manga_reader_screen.dart';
import 'package:manga_app/shared/models/chapter.dart';
import 'package:manga_app/shared/models/chapter_pages.dart';
import 'package:manga_app/shared/models/manga_details.dart';
import 'package:manga_app/shared/widgets/webtoon_safe_image.dart';
import 'package:manga_page_view/manga_page_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApiClient extends ApiClient {
  final int totalPages;
  final List<Chapter> allChapters;

  _FakeApiClient({required this.totalPages, required this.allChapters});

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
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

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

      // Exit reader via system back route (PopScope) to flush Hive save.
      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pumpAndSettle();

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
      await tester.pump(const Duration(milliseconds: 50));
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
          matching: find.byType(AnimatedContainer),
        ),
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
    'Standard paged mode enables allowImplicitScrolling so adjacent pages pre-build before swipe',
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

      final pageView = tester.widget<PageView>(find.byType(PageView));
      expect(pageView.allowImplicitScrolling, true);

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

      // Drag left past the last page boundary (>= 85px pull threshold)
      final gesture = await tester.startGesture(const Offset(450, 480));
      for (int i = 0; i < 8; i++) {
        await gesture.moveBy(const Offset(-20, 0));
        await tester.pump();
      }

      // Pull toast must appear in ready state before release
      expect(find.text('Lepas untuk membuka bab selanjutnya'), findsOneWidget);

      // Release to navigate to Bab 2
      await gesture.up();
      for (int i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(find.textContaining('Bab 2/2'), findsOneWidget);
      expect(find.textContaining('Hlm. 1/2'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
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
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 50)),
      );
      await tester.pump();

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
      await tester.pump(const Duration(milliseconds: 50));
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
      await tester.drag(mpvFinder, const Offset(0, -450));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Hlm. 1/16'), findsNothing);

      // Scroll back to top -> must return to Hlm. 1/16
      await tester.drag(mpvFinder, const Offset(0, 600));
      for (int i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.textContaining('Hlm. 1/16'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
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

      // Far-offscreen page 1 must have unmounted to release GPU textures
      expect(find.text('Gagal memuat hal. 1'), findsNothing);

      // Scroll back to top -> page 1 remounts cleanly
      for (int i = 0; i < 12; i++) {
        await tester.drag(mpvFinder, const Offset(0, 600));
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Gagal memuat hal. 1'), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 50));
    },
  );
}
