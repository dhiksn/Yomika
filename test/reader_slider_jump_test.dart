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
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApiClient extends ApiClient {
  final int totalPages;
  _FakeApiClient({required this.totalPages});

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
    tempDir = await Directory.systemTemp.createTemp('reader_slider_jump_test_');
    await LocalStorage.init(tempDir.path);
    await LocalStorage.setReaderMode('webtoon');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, (call) async {
      if (call.method == 'getBatteryLevel') return 89;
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
    'Dragging webtoon slider from end (43/43) to page 1 updates slider, infobar, and saved page to 1/43',
    (tester) async {
      const totalPages = 43;
      final chapters = [
        Chapter(chapter: '1', title: 'Chapter 1', slug: 'ch-1'),
        Chapter(chapter: '2', title: 'Chapter 2', slug: 'ch-2'),
      ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            parserChannelProvider.overrideWithValue(
              _FakeApiClient(totalPages: totalPages),
            ),
          ],
          child: MaterialApp(
            home: MangaReaderScreen(
              mangaTitle: 'Test Manga',
              mangaSlug: 'test-manga',
              source: 'komiku',
              chapters: chapters,
              initialChapter: chapters.last,
              initialPageHeights: {
                for (int i = 0; i < totalPages; i++) i: 280.0,
              },
              startAtEnd: true,
            ),
          ),
        ),
      );

      try {
        // Let _loadChapterPages and _resumeToEnd settle
        for (int i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }

        // Verify slider is at last page (42 -> 43/43)
        Slider slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.value, (totalPages - 1).toDouble());

        // Trigger slider jump to page 1 (index 0) via Slider callbacks
        slider.onChangeStart!(slider.value);
        slider.onChanged!(0.0);
        slider.onChangeEnd!(0.0);
        await tester.pump(const Duration(milliseconds: 300));

        // Slider MUST remain at 0.0 (page 1), not snap back to 42.0 (43/43)
        slider = tester.widget<Slider>(find.byType(Slider));
        expect(slider.value, 0.0);

        // ListView scroll offset must be at top (0.0)
        final listScrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(listScrollable.position.pixels, 0.0);

        // Hide controls (wait for 3s auto-hide timer) so top HUD infobar renders
        await tester.pump(const Duration(seconds: 4));

        expect(find.textContaining('Hlm. 1/43'), findsOneWidget);
        expect(find.textContaining('100%'), findsNothing);

        // Let Hive real-I/O futures and FakeAsync continuations from _saveProgress complete
        for (int i = 0; i < 5; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }

        // Saved history must reflect page 1, not 43
        final hist = LocalStorage.getHistoryItem('test-manga', source: 'komiku');
        expect(hist, isNotNull);
        expect(hist!['page'], 1);
      } finally {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(seconds: 5));
        // Drain all async Hive writes triggered by dispose() before Hive.close()
        for (int i = 0; i < 20; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
      }
    },
  );
}
