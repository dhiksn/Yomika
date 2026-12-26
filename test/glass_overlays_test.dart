import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/content_mode/content_mode_dialog.dart';
import 'package:manga_app/features/content_mode/transfer_manga_dialog.dart';
import 'package:manga_app/features/translator/widgets/glass_translation_settings_sheet.dart';
import 'package:manga_app/shared/models/content_mode.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpFrames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> _tapAndFlush(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 350));
  });
  await _pumpFrames(tester);
}

class _OverlayHarness extends ConsumerWidget {
  final List<String> results;

  const _OverlayHarness({required this.results});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Scaffold(
      body: Column(
        children: [
          ElevatedButton(
            onPressed: () => showContentModeDialog(context, ref),
            child: const Text('Buka Mode'),
          ),
          ElevatedButton(
            onPressed: () async {
              final result = await showTransferMangaDialog(
                context,
                slug: 'manga-1',
                title: 'Manga Satu',
              );
              results.add('transfer:$result');
            },
            child: const Text('Buka Transfer'),
          ),
          ElevatedButton(
            onPressed: () => showGlassTranslationSettingsSheet(context),
            child: const Text('Buka Translator'),
          ),
        ],
      ),
    );
  }
}

Widget _app(List<String> results) {
  return ProviderScope(
    child: LiquidGlassWidgets.wrap(
      theme: GlassThemeBridge.standardTheme,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) => GlassThemeBridge(child: child!),
        home: _OverlayHarness(results: results),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('glass_overlays_test_');
    await LocalStorage.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('sheet translator kaca bisa dibuka dan ditutup', (tester) async {
    final results = <String>[];
    await tester.pumpWidget(_app(results));
    await _pumpFrames(tester);

    await tester.tap(find.text('Buka Translator'));
    await _pumpFrames(tester);
    expect(find.text('Manga Image Translator'), findsOneWidget);

    await tester.tapAt(const Offset(2, 2));
    await _pumpFrames(tester);
    expect(find.text('Manga Image Translator'), findsNothing);
  });

  testWidgets('sheet Mode Konten bisa ditutup dan memilih mode', (tester) async {
    final results = <String>[];
    await tester.pumpWidget(_app(results));
    await _pumpFrames(tester);

    await tester.tap(find.text('Buka Mode'));
    await _pumpFrames(tester);
    expect(find.text('Pilih library konten komik'), findsOneWidget);
    // Dialog tidak memakai BackdropFilter agar transisi buka/tutup halus.
    expect(find.byType(BackdropFilter), findsNothing);
    expect(find.text('Normal'), findsWidgets);
    expect(find.text('Restricted'), findsWidgets);
    expect(find.text('Kelola'), findsOneWidget);
    expect(find.text('Tutup'), findsOneWidget);
    expect(find.text('Kelola Mode Konten'), findsNothing);
    expect(
      tester.getCenter(find.text('Kelola')).dx,
      lessThan(tester.getCenter(find.text('Tutup')).dx),
    );

    await tester.tapAt(const Offset(2, 2));
    await _pumpFrames(tester);
    expect(find.text('Pilih library konten komik'), findsNothing);

    await tester.tap(find.text('Buka Mode'));
    await _pumpFrames(tester);
    await _tapAndFlush(tester, find.text('Restricted'));
    expect(find.text('Pilih library konten komik'), findsNothing);
    expect(
      LocalStorage.getActiveContentModeId(),
      ContentMode.defaultRestrictedId,
    );
  });

  testWidgets('dialog transfer bisa dibatalkan dengan nilai false', (tester) async {
    final results = <String>[];
    await tester.pumpWidget(_app(results));
    await _pumpFrames(tester);

    await tester.tap(find.text('Buka Transfer'));
    await _pumpFrames(tester);
    expect(find.text('Pindah Mode Konten'), findsOneWidget);
    expect(find.text('Pindahkan'), findsOneWidget);

    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(find.text('Pindah Mode Konten'), findsNothing);
    expect(results, contains('transfer:false'));
  });

  testWidgets('dialog transfer menjalankan prompt tanpa kategori dan memindahkan data', (tester) async {
    await tester.runAsync(() async {
      await LocalStorage.saveFavorite(
        slug: 'manga-1',
        title: 'Manga Satu',
        cover: null,
        source: 'shinigami',
        category: 'Favorit',
      );
      await LocalStorage.saveHistory(
        slug: 'manga-1',
        title: 'Manga Satu',
        cover: null,
        chapterSlug: 'ch-1',
        chapterTitle: 'Chapter 1',
        source: 'shinigami',
        page: 1,
        totalPages: 10,
      );
    });

    final results = <String>[];
    await tester.pumpWidget(_app(results));
    await _pumpFrames(tester);

    await tester.tap(find.text('Buka Transfer'));
    await _pumpFrames(tester);
    await _tapAndFlush(tester, find.text('Pindahkan'));
    expect(find.text('Kategori di Mode Tujuan'), findsOneWidget);

    await _tapAndFlush(tester, find.text('Tanpa Kategori'));
    expect(find.text('Pindah Mode Konten'), findsNothing);
    expect(find.text('Kategori di Mode Tujuan'), findsNothing);
    expect(results, contains('transfer:true'));
    await tester.runAsync(() async {
      for (var i = 0; i < 30; i++) {
        final moved = LocalStorage.getHistory(modeId: ContentMode.defaultRestrictedId)
            .any((item) => item['slug'] == 'manga-1');
        final cleared = LocalStorage.getHistory(modeId: ContentMode.defaultNormalId).isEmpty;
        if (moved && cleared) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
          break;
        }
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    });
    expect(
      LocalStorage.getHistory(modeId: ContentMode.defaultRestrictedId)
          .any((item) => item['slug'] == 'manga-1'),
      isTrue,
    );
  });

  testWidgets('dialog buat kategori memvalidasi dan menyimpan kategori', (tester) async {
    final results = <String>[];
    await tester.pumpWidget(_app(results));
    await _pumpFrames(tester);

    await tester.tap(find.text('Buka Transfer'));
    await _pumpFrames(tester);
    await _tapAndFlush(tester, find.text('Buat Kategori'));
    expect(find.text('Nama Kategori'), findsOneWidget);

    await tester.tap(find.text('Simpan'));
    await _pumpFrames(tester);
    expect(find.text('Nama kategori tidak boleh kosong'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Kategori Baru');
    await _tapAndFlush(tester, find.text('Simpan'));
    expect(find.text('Nama Kategori'), findsNothing);
    expect(
      LocalStorage.getFavoriteCategories(
        modeId: ContentMode.defaultRestrictedId,
      ),
      contains('Kategori Baru'),
    );
    expect(find.text('Kategori Baru'), findsWidgets);

    await tester.tap(find.text('Batal'));
    await _pumpFrames(tester);
    expect(find.text('Pindah Mode Konten'), findsNothing);
    expect(results, contains('transfer:false'));
  });
}
