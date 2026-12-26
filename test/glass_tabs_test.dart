import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/providers/app_providers.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/explore/favorites_by_source_screen.dart';
import 'package:manga_app/features/explore/search_screen.dart';
import 'package:manga_app/features/favorites/favorites_screen.dart';
import 'package:manga_app/shared/models/content_mode.dart';
import 'package:manga_app/shared/models/manga_source.dart';
import 'package:manga_app/shared/widgets/glass_page_scaffold.dart';
import 'package:manga_app/shared/widgets/kotatsu_search_bar.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

Future<void> _pumpFrames(WidgetTester tester, {int frames = 10}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(Widget home) {
  return ProviderScope(
    child: LiquidGlassWidgets.wrap(
      theme: GlassThemeBridge.standardTheme,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) => GlassThemeBridge(child: child!),
        home: home,
      ),
    ),
  );
}

Widget _favoritesBySourceApp() {
  return ProviderScope(
    overrides: [
      sourcesListProvider.overrideWith(
        (ref) async => <MangaSource>[],
      ),
    ],
    child: LiquidGlassWidgets.wrap(
      theme: GlassThemeBridge.standardTheme,
      child: MaterialApp(
        theme: ThemeData(useMaterial3: true),
        builder: (context, child) => GlassThemeBridge(child: child!),
        home: const FavoritesBySourceScreen(),
      ),
    ),
  );
}

Future<void> _swipeTab(WidgetTester tester, {required bool left}) async {
  await tester.fling(
    find.byType(TabBarView),
    Offset(left ? -600 : 600, 0),
    1000,
  );
  await _pumpFrames(tester, frames: 8);
}

Finder _currentGridFinder(WidgetTester tester) {
  final finder = find.byType(GridView);
  expect(finder, findsWidgets);
  final count = finder.evaluate().length;
  for (var i = 0; i < count; i++) {
    final item = finder.at(i);
    final box = tester.renderObject<RenderBox>(item);
    if (!box.hasSize) continue;
    final dx = box.localToGlobal(Offset.zero).dx;
    if (dx.abs() < 1) {
      return item;
    }
  }
  fail('No current GridView found');
}

int _visibleGridCount(WidgetTester tester) {
  final grid = tester.widget<GridView>(_currentGridFinder(tester));
  final delegate = grid.childrenDelegate as SliverChildBuilderDelegate;
  return delegate.estimatedChildCount ?? 0;
}

ScrollController _visibleGridController(WidgetTester tester) {
  final grid = tester.widget<GridView>(_currentGridFinder(tester));
  expect(grid.controller, isNotNull);
  return grid.controller!;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('glass_tabs_test_');
    await LocalStorage.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets(
    'FavoritesScreen: kategori swipe, jumlah item, dan posisi scroll tetap',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.setActiveContentModeId(
          ContentMode.defaultRestrictedId,
        );
        await LocalStorage.saveFavoriteCategories(['A', 'B']);
        await LocalStorage.setAllFavoritesVisible(true);
        await LocalStorage.setFavoritesListMode('grid');
        await LocalStorage.setFavoritesGridColumns(3);

        for (var i = 1; i <= 12; i++) {
          await LocalStorage.saveFavorite(
            slug: 'a-$i',
            title: 'A Manga $i',
            cover: null,
            source: 'shinigami',
            categories: const ['A'],
            addedAt: i,
          );
        }
        for (var i = 1; i <= 9; i++) {
          await LocalStorage.saveFavorite(
            slug: 'b-$i',
            title: 'B Manga $i',
            cover: null,
            source: 'shinigami',
            categories: const ['B'],
            addedAt: 100 + i,
          );
        }
      });

      await tester.pumpWidget(_app(const FavoritesScreen()));
      await _pumpFrames(tester);

      expect(find.byType(GlassSegmentedControl), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Semua kesukaan · 21'), findsOneWidget);
      expect(find.text('A · 12'), findsOneWidget);
      expect(find.text('B · 9'), findsOneWidget);
      expect(_visibleGridCount(tester), 21);

      final controllerAll = _visibleGridController(tester);
      await tester.drag(
        _currentGridFinder(tester),
        const Offset(0, -450),
      );
      await _pumpFrames(tester, frames: 8);
      final offsetAll = controllerAll.offset;
      expect(offsetAll, greaterThan(0));

      await _swipeTab(tester, left: true);
      expect(find.text('A · 12'), findsOneWidget);
      expect(_visibleGridCount(tester), 12);

      await _swipeTab(tester, left: true);
      expect(find.text('B · 9'), findsOneWidget);
      expect(_visibleGridCount(tester), 9);

      await _swipeTab(tester, left: false);
      await _swipeTab(tester, left: false);
      expect(_visibleGridCount(tester), 21);
      expect(_visibleGridController(tester).offset, closeTo(offsetAll, 0.5));
    },
  );

  testWidgets(
    'FavoritesBySourceScreen: sumber swipe, jumlah item, dan posisi scroll tetap',
    (tester) async {
      await tester.runAsync(() async {
        await LocalStorage.setActiveContentModeId(
          ContentMode.defaultRestrictedId,
        );
        await LocalStorage.setFavoritesListMode('grid');
        await LocalStorage.setFavoritesGridColumns(3);

        for (var i = 1; i <= 12; i++) {
          await LocalStorage.saveFavorite(
            slug: 'alpha-$i',
            title: 'Alpha Manga $i',
            cover: null,
            source: 'alpha',
            addedAt: i,
          );
        }
        for (var i = 1; i <= 9; i++) {
          await LocalStorage.saveFavorite(
            slug: 'beta-$i',
            title: 'Beta Manga $i',
            cover: null,
            source: 'beta',
            addedAt: 100 + i,
          );
        }
      });

      await tester.pumpWidget(_favoritesBySourceApp());
      await _pumpFrames(tester);

      expect(find.byType(GlassSegmentedControl), findsOneWidget);
      expect(find.byType(TabBar), findsNothing);
      expect(find.text('Semua Sumber · 21'), findsOneWidget);
      expect(find.text('Alpha · 12'), findsOneWidget);
      expect(find.text('Beta · 9'), findsOneWidget);
      expect(_visibleGridCount(tester), 21);

      final controllerAll = _visibleGridController(tester);
      await tester.drag(
        _currentGridFinder(tester),
        const Offset(0, -450),
      );
      await _pumpFrames(tester, frames: 8);
      final offsetAll = controllerAll.offset;
      expect(offsetAll, greaterThan(0));

      await _swipeTab(tester, left: true);
      expect(find.text('Alpha · 12'), findsOneWidget);
      expect(_visibleGridCount(tester), 12);

      await _swipeTab(tester, left: true);
      expect(find.text('Beta · 9'), findsOneWidget);
      expect(_visibleGridCount(tester), 9);

      await _swipeTab(tester, left: false);
      await _swipeTab(tester, left: false);
      expect(_visibleGridCount(tester), 21);
      expect(_visibleGridController(tester).offset, closeTo(offsetAll, 0.5));
    },
  );

  testWidgets('SearchScreen memakai GlassPageScaffold dan GlassAppBar', (
    tester,
  ) async {
    await tester.pumpWidget(_app(const SearchScreen()));
    await _pumpFrames(tester);

    expect(find.byType(GlassPageScaffold), findsOneWidget);
    expect(find.byType(GlassAppBar), findsOneWidget);
    expect(find.byType(AppBar), findsNothing);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.byIcon(Icons.filter_alt_outlined), findsOneWidget);
  });

  testWidgets('Header KotatsuSearchView memakai GlassSearchBar', (tester) async {
    await tester.pumpWidget(_app(const KotatsuSearchView()));
    await tester.pump(const Duration(milliseconds: 400));
    await _pumpFrames(tester, frames: 4);

    expect(find.byType(GlassSearchBar), findsOneWidget);
    expect(find.byTooltip('Kembali'), findsOneWidget);
    expect(find.byTooltip('Cari'), findsOneWidget);
    expect(find.byIcon(Icons.search_rounded), findsOneWidget);
  });
}
