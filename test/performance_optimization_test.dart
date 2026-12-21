import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/shared/widgets/visible_listenable_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('perf_opt_test_');
    await LocalStorage.init(tempDir.path);
  });

  tearDown(() async {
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
    'VisibleListenableBuilder defers rebuilds when offscreen and flushes when visible',
    (tester) async {
      final counter = ValueNotifier<int>(0);
      final visible = ValueNotifier<bool>(true);
      int buildCount = 0;

      await tester.pumpWidget(
        MaterialApp(
          home: ValueListenableBuilder<bool>(
            valueListenable: visible,
            builder: (context, isVis, _) {
              return TabVisibilityScope(
                isVisible: isVis,
                child: VisibleListenableBuilder(
                  listenable: counter,
                  builder: (context, _) {
                    buildCount++;
                    return Text('count=${counter.value}');
                  },
                ),
              );
            },
          ),
        ),
      );

      expect(buildCount, 1);
      expect(find.text('count=0'), findsOneWidget);

      // Hide tab and fire multiple updates -> zero extra rebuilds while hidden
      visible.value = false;
      await tester.pump();
      final buildsWhenHidden = buildCount;

      counter.value = 1;
      counter.value = 2;
      counter.value = 3;
      await tester.pump();
      expect(buildCount, buildsWhenHidden);

      // Become visible again -> rebuilds once with latest value
      visible.value = true;
      await tester.pump();
      expect(find.text('count=3'), findsOneWidget);
      expect(buildCount, buildsWhenHidden + 1);
    },
  );

  testWidgets(
    'LocalStorage.getSavedCoverPath caches misses and updates on savePersistentCover',
    (tester) async {
      await tester.runAsync(() async {
        expect(
          LocalStorage.getSavedCoverPath('test-cover-slug', source: 'komiku'),
          isNull,
        );

        final saved = await LocalStorage.savePersistentCover(
          'test-cover-slug',
          List<int>.filled(256, 42),
          source: 'komiku',
        );
        expect(saved, isNotNull);

        final resolved = LocalStorage.getSavedCoverPath(
          'test-cover-slug',
          source: 'komiku',
        );
        expect(resolved, saved!.path);
      });
    },
  );
}
