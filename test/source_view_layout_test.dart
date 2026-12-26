import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:manga_app/core/network/api_client.dart';
import 'package:manga_app/core/providers/app_providers.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/core/theme/app_theme.dart';
import 'package:manga_app/core/theme/glass_theme_bridge.dart';
import 'package:manga_app/features/explore/source_view_screen.dart';
import 'package:manga_app/shared/models/genre.dart';
import 'package:manga_app/shared/models/manga_item.dart';
import 'package:manga_app/shared/models/manga_source.dart';
import 'package:manga_app/shared/models/pagination.dart';
import 'package:manga_app/shared/widgets/predictive_back_bottom_sheet.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeApiClient extends ApiClient {
  @override
  Future<List<MangaSource>> getSources({bool forceRefresh = false}) async {
    return [MangaSource(id: 'softkomik', name: 'Softkomik')];
  }

  @override
  Future<List<Genre>> getGenres(String source) async {
    return [
      Genre(name: 'Action', slug: 'action'),
      Genre(name: 'Romance', slug: 'romance'),
      Genre(name: 'Fantasy', slug: 'fantasy'),
    ];
  }

  @override
  Future<({List<MangaItem> data, Pagination? pagination})> getList(
    String source, {
    int page = 1,
    String? sort,
    String? status,
    String? genre,
    String? type,
    String? category,
    String? tema,
    String? demografis,
  }) async {
    return (
      data: List.generate(
        6,
        (i) => MangaItem(
          title: 'Komik ${i + 1}',
          slug: 'komik-${i + 1}',
          source: source,
        ),
      ),
      pagination: Pagination(page: page, hasNextPage: false),
    );
  }
}

Future<void> _pumpFrames(WidgetTester tester, {int frames = 12}) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Widget _app(ThemeData theme, Widget home) {
  return ProviderScope(
    overrides: [
      parserChannelProvider.overrideWithValue(_FakeApiClient()),
    ],
    child: LiquidGlassWidgets.wrap(
      theme: GlassThemeBridge.standardTheme,
      child: MaterialApp(
        theme: theme,
        builder: (context, child) => GlassThemeBridge(child: child!),
        home: home,
      ),
    ),
  );
}

Color? _chipColor(WidgetTester tester, String label) {
  final materials = tester.widgetList<Material>(
    find.ancestor(of: find.text(label), matching: find.byType(Material)),
  );
  for (final material in materials) {
    if (material.shape is StadiumBorder) {
      return material.color;
    }
  }
  return null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('source_view_layout_test_');
    await LocalStorage.init(tempDir.path);
  });

  tearDown(() async {
    await Hive.close();
    if (tempDir.existsSync()) {
      await tempDir.delete(recursive: true);
    }
  });

  testWidgets('SourceView mempertahankan SliverAppBar hero', (tester) async {
    await tester.pumpWidget(
      _app(
        AppTheme.lightTheme,
        const SourceViewScreen(
          key: ValueKey('hero-source-view'),
          sourceId: 'softkomik',
          sourceName: 'Softkomik',
        ),
      ),
    );
    await _pumpFrames(tester);

    expect(find.byType(SliverAppBar), findsOneWidget);
    expect(find.text('Softkomik'), findsWidgets);
    expect(find.text('Genre'), findsOneWidget);
  });

  testWidgets(
    'Filter chips solid, 48dp, warna mengikuti colorScheme di terang/gelap/AMOLED',
    (tester) async {
      var index = 0;
      for (final theme in [
        AppTheme.lightTheme,
        AppTheme.darkTheme,
        AppTheme.amoledTheme,
      ]) {
        index++;
        await tester.pumpWidget(
          _app(
            theme,
            SourceViewScreen(
              key: ValueKey('chips-source-view-$index'),
              sourceId: 'softkomik',
              sourceName: 'Softkomik',
            ),
          ),
        );
        await _pumpFrames(tester);

        final scheme = theme.colorScheme;
        expect(_chipColor(tester, 'Genre'), scheme.surfaceContainerHigh);
        expect(_chipColor(tester, 'Kategori: Normal'), scheme.surfaceContainerHigh);
        expect(_chipColor(tester, 'Action'), scheme.surfaceContainerHigh);

        final actionInk = find.ancestor(
          of: find.text('Action'),
          matching: find.byType(InkWell),
        );
        expect(actionInk, findsWidgets);
        expect(tester.getSize(actionInk.first).height, lessThanOrEqualTo(36));

        final hitTarget = find.ancestor(
          of: find.text('Action'),
          matching: find.byType(ConstrainedBox),
        );
        expect(hitTarget, findsWidgets);
        expect(
          tester.getSize(hitTarget.first).height,
          greaterThanOrEqualTo(48),
        );

        await tester.tap(find.text('Action'));
        await _pumpFrames(tester);

        expect(_chipColor(tester, 'Action'), scheme.secondaryContainer);
        expect(
          _chipColor(tester, 'Action'),
          isNot(_chipColor(tester, 'Romance')),
        );
      }
    },
  );

  testWidgets(
    'Kategori Softkomik memakai GlassMenuDropdown dan search field memakai colorScheme',
    (tester) async {
      await tester.pumpWidget(
        _app(
          AppTheme.lightTheme,
          const SourceViewScreen(
            key: ValueKey('dropdown-source-view'),
            sourceId: 'softkomik',
            sourceName: 'Softkomik',
          ),
        ),
      );
      await _pumpFrames(tester);

      expect(find.byType(PopupMenuButton), findsNothing);
      expect(find.byType(GlassMenu), findsNWidgets(2));

      await tester.tap(find.text('Kategori: Normal'));
      await _pumpFrames(tester, frames: 16);

      expect(find.text('Semua'), findsOneWidget);
      expect(find.text('Sensitive & NSFW'), findsOneWidget);

      await tester.tap(find.text('Semua'));
      await _pumpFrames(tester, frames: 16);
      expect(find.text('Kategori: Semua'), findsOneWidget);

      await tester.tap(find.byTooltip('Cari Komik'));
      await _pumpFrames(tester);

      final textField = tester.widget<TextField>(find.byType(TextField));
      final scheme = AppTheme.lightTheme.colorScheme;
      expect(textField.decoration?.filled, isTrue);
      expect(textField.decoration?.fillColor, scheme.surfaceContainerHigh);
      expect(textField.style?.color, scheme.onSurface);
    },
  );

  testWidgets(
    'Bottom sheet SourceView memakai route transparan agar predictive back tidak menempel',
    (tester) async {
      await tester.pumpWidget(
        _app(
          AppTheme.lightTheme,
          const SourceViewScreen(
            key: ValueKey('predictive-sheet-source-view'),
            sourceId: 'softkomik',
            sourceName: 'Softkomik',
          ),
        ),
      );
      await _pumpFrames(tester);

      await tester.tap(find.byTooltip('Show menu'));
      await _pumpFrames(tester, frames: 16);
      await tester.tap(find.text('Saring'));
      await _pumpFrames(tester);

      expect(find.byType(PredictiveBackBottomSheet), findsOneWidget);
      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(sheet.backgroundColor, Colors.transparent);
      expect(sheet.elevation, 0);
      final panel = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(PredictiveBackBottomSheet),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(
        panel.color,
        AppTheme.lightTheme.colorScheme.surfaceContainerHigh,
      );
    },
  );
}
