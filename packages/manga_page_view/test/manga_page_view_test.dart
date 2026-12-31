import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_page_view/manga_page_view.dart';

/// Records the exact global top-left Y coordinate painted on every frame.
class _PaintProbe extends SingleChildRenderObjectWidget {
  const _PaintProbe({
    required this.onPaint,
    required super.child,
  });

  final void Function(double globalTopY) onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintProbe(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPaintProbe renderObject,
  ) {
    renderObject.onPaint = onPaint;
  }
}

class _RenderPaintProbe extends RenderProxyBox {
  _RenderPaintProbe(this.onPaint);

  void Function(double globalTopY) onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint(localToGlobal(Offset.zero).dy);
    super.paint(context, offset);
  }
}

double _globalTop(WidgetTester tester, Key key) {
  return (tester.renderObject(find.byKey(key)) as RenderBox)
      .localToGlobal(Offset.zero)
      .dy;
}

Future<void> _pumpContinuousReader(
  WidgetTester tester, {
  required MangaPageViewController controller,
  required Map<int, ValueNotifier<double>> pageHeights,
  required int probeIndex,
  required List<double> paintedYs,
  Size viewportSize = const Size(400, 800),
  int pageCount = 6,
  double initialZoomLevel = 1.0,
}) async {
  await tester.binding.setSurfaceSize(viewportSize);
  await tester.pumpWidget(
    Directionality(
      textDirection: TextDirection.ltr,
      child: SizedBox.fromSize(
        size: viewportSize,
        child: MangaPageView(
          controller: controller,
          mode: MangaPageViewMode.continuous,
          direction: MangaPageViewDirection.down,
          pageCount: pageCount,
          options: MangaPageViewOptions(
            initialPageSize: Size(viewportSize.width, 400),
            initialZoomLevel: initialZoomLevel,
            minZoomLevel: 1.0,
            maxZoomLevel: 3.5,
            precacheAhead: pageCount,
            precacheBehind: pageCount,
            initialFadeInDuration: Duration.zero,
          ),
          pageBuilder: (context, index) {
            return ValueListenableBuilder<double>(
              valueListenable: pageHeights[index]!,
              builder: (context, height, _) {
                final box = SizedBox(
                  key: ValueKey('test_page_$index'),
                  width: viewportSize.width,
                  height: height,
                );
                if (index == probeIndex) {
                  return _PaintProbe(
                    onPaint: (y) => paintedYs.add(y),
                    child: box,
                  );
                }
                return box;
              },
            );
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _jumpTo(
  WidgetTester tester,
  MangaPageViewController controller,
  int pageIndex, {
  double? intraPageRatio,
}) async {
  if (intraPageRatio != null) {
    controller.moveToPageWithRatio(pageIndex, intraPageRatio);
  } else {
    controller.moveToPage(pageIndex);
  }
  tester.binding.ensureVisualUpdate();
  await tester.pump();
  await tester.pump();
  await tester.pump();
}

void main() {
  testWidgets(
    'single page above current page resizing keeps painted Y anchored on every frame',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 6; i++) i: ValueNotifier<double>(400.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 3,
        paintedYs: paintedYs,
      );
      await _jumpTo(tester, controller, 3);

      final yBefore = _globalTop(tester, const ValueKey('test_page_3'));
      paintedYs.clear();

      pageHeights[1]!.value = 1000.0;
      await tester.pump();
      final yAfterN = _globalTop(tester, const ValueKey('test_page_3'));
      await tester.pump();
      final yAfterN1 = _globalTop(tester, const ValueKey('test_page_3'));

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(
          paintedYs[i],
          closeTo(yBefore, 0.5),
          reason: 'Frame $i painted page 3 at ${paintedYs[i]}, expected $yBefore',
        );
      }
      expect(yAfterN, closeTo(yBefore, 0.5));
      expect(yAfterN1, closeTo(yBefore, 0.5));
    },
  );

  testWidgets(
    'multiple pages above current page resizing in the same frame keep painted Y anchored',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 6; i++) i: ValueNotifier<double>(400.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 4,
        paintedYs: paintedYs,
      );
      await _jumpTo(tester, controller, 4);

      final yBefore = _globalTop(tester, const ValueKey('test_page_4'));
      paintedYs.clear();

      pageHeights[0]!.value = 900.0;
      pageHeights[1]!.value = 1200.0;
      pageHeights[2]!.value = 700.0;
      await tester.pump();
      await tester.pump();

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(
          paintedYs[i],
          closeTo(yBefore, 0.5),
          reason: 'Frame $i painted page 4 at ${paintedYs[i]}, expected $yBefore',
        );
      }
      expect(_globalTop(tester, const ValueKey('test_page_4')), closeTo(yBefore, 0.5));
    },
  );

  testWidgets(
    'page above resizing while zoomed keeps painted Y anchored',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 6; i++) i: ValueNotifier<double>(400.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 3,
        paintedYs: paintedYs,
        initialZoomLevel: 2.0,
      );
      await _jumpTo(tester, controller, 3);

      final yBefore = _globalTop(tester, const ValueKey('test_page_3'));
      paintedYs.clear();

      pageHeights[1]!.value = 1000.0;
      await tester.pump();
      await tester.pump();

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(
          paintedYs[i],
          closeTo(yBefore, 0.5),
          reason: 'Zoomed frame $i painted page 3 at ${paintedYs[i]}, expected $yBefore',
        );
      }
      expect(_globalTop(tester, const ValueKey('test_page_3')), closeTo(yBefore, 0.5));
    },
  );

  testWidgets(
    'resume with intraPageRatio stays anchored when page above resizes after resume settles',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 6; i++) i: ValueNotifier<double>(800.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 3,
        paintedYs: paintedYs,
      );
      await _jumpTo(tester, controller, 3, intraPageRatio: 0.5);

      final yBefore = _globalTop(tester, const ValueKey('test_page_3'));
      expect(yBefore, closeTo(0.0, 1.0));

      paintedYs.clear();
      pageHeights[0]!.value = 1500.0;
      await tester.pump();
      await tester.pump();

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(
          paintedYs[i],
          closeTo(yBefore, 0.5),
          reason: 'Resume frame $i painted page 3 at ${paintedYs[i]}, expected $yBefore',
        );
      }
      expect(_globalTop(tester, const ValueKey('test_page_3')), closeTo(yBefore, 0.5));
    },
  );

  testWidgets(
    'page below current page resizing does not shift visible current page',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 6; i++) i: ValueNotifier<double>(400.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 2,
        paintedYs: paintedYs,
      );
      await _jumpTo(tester, controller, 2);

      final yBefore = _globalTop(tester, const ValueKey('test_page_2'));
      paintedYs.clear();

      pageHeights[4]!.value = 2000.0;
      await tester.pump();
      await tester.pump();

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(paintedYs[i], closeTo(yBefore, 0.5));
      }
    },
  );

  testWidgets(
    'active fling does not jump when page above resizes mid-fling',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 10; i++) i: ValueNotifier<double>(600.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 5,
        paintedYs: paintedYs,
        pageCount: 10,
      );
      await _jumpTo(tester, controller, 5);

      await tester.fling(
        find.byType(MangaPageView),
        const Offset(0, -180),
        1200,
      );
      await tester.pump(const Duration(milliseconds: 16));
      final yBeforeResize = _globalTop(tester, const ValueKey('test_page_5'));

      paintedYs.clear();
      pageHeights[1]!.value = 1500.0;
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));

      expect(paintedYs, isNotEmpty);
      for (int i = 0; i < paintedYs.length; i++) {
        expect(
          paintedYs[i],
          lessThanOrEqualTo(yBeforeResize + 2.0),
          reason:
              'Mid-fling frame $i jumped downward to ${paintedYs[i]} from $yBeforeResize',
        );
        expect(
          (paintedYs[i] - yBeforeResize).abs(),
          lessThan(120.0),
          reason:
              'Mid-fling frame $i jumped unexpectedly: ${paintedYs[i]} vs $yBeforeResize',
        );
      }
    },
  );

  testWidgets(
    'resume on page 0 with intraPageRatio scrolls to exact middle of tall webtoon page',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 4; i++) i: ValueNotifier<double>(i == 0 ? 4000.0 : 800.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 0,
        paintedYs: paintedYs,
        pageCount: 4,
      );
      await _jumpTo(tester, controller, 0, intraPageRatio: 0.35);

      // page 0 height=4000, ratio=0.35 -> 1400, viewportCenter=400 -> offset=1000 -> page0.top = -1000.
      final yAfter = _globalTop(tester, const ValueKey('test_page_0'));
      expect(yAfter, closeTo(-1000.0, 1.0));
      expect(controller.currentIntraPageRatio, closeTo(0.35, 0.01));
    },
  );

  testWidgets(
    'resume on page 0 with intraPageRatio re-anchors automatically when page 0 grows from placeholder to tall strip',
    (tester) async {
      final controller = MangaPageViewController();
      final pageHeights = <int, ValueNotifier<double>>{
        for (int i = 0; i < 4; i++) i: ValueNotifier<double>(i == 0 ? 261.4 : 800.0),
      };
      final paintedYs = <double>[];

      addTearDown(() async {
        controller.dispose();
        for (final n in pageHeights.values) {
          n.dispose();
        }
        await tester.binding.setSurfaceSize(null);
      });

      await _pumpContinuousReader(
        tester,
        controller: controller,
        pageHeights: pageHeights,
        probeIndex: 0,
        paintedYs: paintedYs,
        viewportSize: const Size(392.7, 872.7),
        pageCount: 4,
      );
      await _jumpTo(tester, controller, 0, intraPageRatio: 0.5454);

      // Initially clamped to top because page 0 is only 261.4px tall.
      expect(_globalTop(tester, const ValueKey('test_page_0')), closeTo(0.0, 1.0));

      // Now page 0 finishes decoding/slicing to its real 18,361px height.
      pageHeights[0]!.value = 18361.0;
      await tester.pump();
      await tester.pump();

      const expectedOffset = 18361.0 * 0.5454 - (872.7 / 2);
      expect(
        _globalTop(tester, const ValueKey('test_page_0')),
        closeTo(-expectedOffset, 2.0),
      );
      expect(controller.currentIntraPageRatio, closeTo(0.5454, 0.01));
    },
  );
}
