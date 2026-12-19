import 'dart:ui' show ImageFilter;
import 'package:flutter/material.dart';

/// M3 Expressive translucent bottom bar featuring previous/next chapter buttons,
/// a pill-shaped slider with modern bar thumb, chapter list button, and settings button.
class ReaderBottomBar extends StatelessWidget {
  final bool visible;
  final int currentPageIndex;
  final int totalPages;
  final bool hasPreviousChapter;
  final bool hasNextChapter;
  final bool isRtl;
  final VoidCallback onPreviousChapter;
  final VoidCallback onNextChapter;
  final VoidCallback onOpenChapterList;
  final VoidCallback onOpenSettings;
  final ValueChanged<int> onSliderDragStart;
  final ValueChanged<int> onSliderChanged;
  final ValueChanged<int> onSliderDragEnd;

  const ReaderBottomBar({
    super.key,
    required this.visible,
    required this.currentPageIndex,
    required this.totalPages,
    required this.hasPreviousChapter,
    required this.hasNextChapter,
    this.isRtl = false,
    required this.onPreviousChapter,
    required this.onNextChapter,
    required this.onOpenChapterList,
    required this.onOpenSettings,
    required this.onSliderDragStart,
    required this.onSliderChanged,
    required this.onSliderDragEnd,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomPad = MediaQuery.paddingOf(context).bottom;
    final hasPages = totalPages > 0;
    final isSinglePage = totalPages <= 1;
    final maxIdx = hasPages ? (totalPages - 1).toDouble() : 1.0;
    final sliderVal = hasPages
        ? currentPageIndex.clamp(0, totalPages - 1).toDouble()
        : 0.0;
    final divisions = totalPages > 1 ? totalPages - 1 : null;

    return Positioned(
      left: 0,
      right: 0,
      bottom: 0,
      child: IgnorePointer(
        ignoring: !visible,
        child: AnimatedOpacity(
          opacity: visible ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: AnimatedSlide(
            offset: visible ? Offset.zero : const Offset(0, 0.35),
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            child: ClipRect(
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                child: Container(
                  padding: EdgeInsets.fromLTRB(10, 8, 10, bottomPad + 8),
                  decoration: BoxDecoration(
                    color: const Color(0xCC111318),
                    border: Border(
                      top: BorderSide(
                        color: Colors.white.withValues(alpha: 0.08),
                        width: 0.8,
                      ),
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Page indicator badge + Chapter navigation + Pill Slider
                      Row(
                        children: [
                          IconButton(
                            iconSize: 28,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              color: hasPreviousChapter
                                  ? Colors.white
                                  : Colors.white30,
                            ),
                            tooltip: 'Bab Sebelumnya',
                            onPressed:
                                hasPreviousChapter ? onPreviousChapter : null,
                          ),
                          Expanded(
                            child: hasPages
                                ? Directionality(
                                    textDirection: isRtl
                                        ? TextDirection.rtl
                                        : TextDirection.ltr,
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 16,
                                        trackShape: _PillSliderTrackShape(
                                          divisions: divisions ?? 0,
                                        ),
                                        thumbShape: const _BarSliderThumbShape(),
                                        overlayShape:
                                            const RoundSliderOverlayShape(
                                          overlayRadius: 18,
                                        ),
                                        activeTrackColor:
                                            theme.colorScheme.primary,
                                        inactiveTrackColor:
                                            const Color(0xFF2C313B),
                                        thumbColor: Colors.white,
                                        valueIndicatorShape:
                                            const PaddleSliderValueIndicatorShape(),
                                        valueIndicatorColor:
                                            theme.colorScheme.primaryContainer,
                                        valueIndicatorTextStyle: TextStyle(
                                          color: theme
                                              .colorScheme.onPrimaryContainer,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 12.5,
                                        ),
                                      ),
                                      child: Slider(
                                        value: sliderVal,
                                        min: 0.0,
                                        max: maxIdx,
                                        divisions: divisions,
                                        label:
                                            '${currentPageIndex + 1} / $totalPages',
                                        onChangeStart: isSinglePage
                                            ? null
                                            : (v) =>
                                                onSliderDragStart(v.round()),
                                        onChanged: isSinglePage
                                            ? null
                                            : (v) => onSliderChanged(v.round()),
                                        onChangeEnd: isSinglePage
                                            ? null
                                            : (v) => onSliderDragEnd(v.round()),
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                          IconButton(
                            iconSize: 28,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              color:
                                  hasNextChapter ? Colors.white : Colors.white30,
                            ),
                            tooltip: 'Bab Berikutnya',
                            onPressed: hasNextChapter ? onNextChapter : null,
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      // Bottom Action Row: Page Counter + Chapter List + Reader Settings
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: Colors.white.withValues(alpha: 0.08),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Text(
                                hasPages
                                    ? 'Halaman ${currentPageIndex + 1} / $totalPages'
                                    : 'Memuat...',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  icon: const Icon(
                                    Icons.format_list_bulleted_rounded,
                                    color: Colors.white,
                                  ),
                                  tooltip: 'Daftar Bab',
                                  onPressed: onOpenChapterList,
                                ),
                                IconButton(
                                  icon: const Icon(
                                    Icons.tune_rounded,
                                    color: Colors.white,
                                  ),
                                  tooltip: 'Pengaturan Reader',
                                  onPressed: onOpenSettings,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PillSliderTrackShape extends SliderTrackShape {
  final int divisions;

  const _PillSliderTrackShape({this.divisions = 0});

  @override
  Rect getPreferredRect({
    required RenderBox parentBox,
    Offset offset = Offset.zero,
    required SliderThemeData sliderTheme,
    bool isEnabled = false,
    bool isDiscrete = false,
  }) {
    const double trackHeight = 16.0;
    final double trackLeft = offset.dx + 10.0;
    final double trackTop =
        offset.dy + (parentBox.size.height - trackHeight) / 2;
    final double trackWidth =
        (parentBox.size.width - 20.0).clamp(0.0, double.infinity);
    return Rect.fromLTWH(trackLeft, trackTop, trackWidth, trackHeight);
  }

  @override
  void paint(
    PaintingContext context,
    Offset offset, {
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required Animation<double> enableAnimation,
    required TextDirection textDirection,
    required Offset thumbCenter,
    Offset? secondaryOffset,
    bool isDiscrete = false,
    bool isEnabled = false,
  }) {
    final trackRect = getPreferredRect(
      parentBox: parentBox,
      offset: offset,
      sliderTheme: sliderTheme,
      isEnabled: isEnabled,
      isDiscrete: isDiscrete,
    );

    final canvas = context.canvas;
    final inactiveColor =
        sliderTheme.inactiveTrackColor ?? const Color(0xFF2C313B);
    final activeColor =
        sliderTheme.activeTrackColor ?? const Color(0xFF8AB4F8);

    final pillRect = Rect.fromLTRB(
      trackRect.left - 6.0,
      trackRect.top,
      trackRect.right + 6.0,
      trackRect.bottom,
    );
    final fullRRect = RRect.fromRectAndRadius(
      pillRect,
      const Radius.circular(8.0),
    );

    canvas.drawRRect(fullRRect, Paint()..color = inactiveColor);

    final bool isRtl = textDirection == TextDirection.rtl;
    final Rect activeRect = isRtl
        ? Rect.fromLTRB(
            thumbCenter.dx.clamp(pillRect.left, pillRect.right),
            pillRect.top,
            pillRect.right,
            pillRect.bottom,
          )
        : Rect.fromLTRB(
            pillRect.left,
            pillRect.top,
            thumbCenter.dx.clamp(pillRect.left, pillRect.right),
            pillRect.bottom,
          );

    if (activeRect.width > 0) {
      canvas.save();
      canvas.clipRRect(fullRRect);
      canvas.drawRect(activeRect, Paint()..color = activeColor);
      canvas.restore();
    }

    if (divisions > 1) {
      final trackWidth = trackRect.width;
      final centerY = trackRect.center.dy;
      final spacing = trackWidth / divisions;
      final step = spacing < 8.0 ? (8.0 / spacing).ceil() : 1;

      for (int i = 0; i <= divisions; i += step) {
        final dotX = trackRect.left + (i * (trackWidth / divisions));
        if ((dotX - thumbCenter.dx).abs() < 4.5) continue;
        final isActive = isRtl ? dotX > thumbCenter.dx : dotX < thumbCenter.dx;
        canvas.drawCircle(
          Offset(dotX, centerY),
          1.8,
          Paint()
            ..color = isActive ? const Color(0xFF101824) : Colors.white54,
        );
      }
    }
  }
}

class _BarSliderThumbShape extends SliderComponentShape {
  const _BarSliderThumbShape();

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => const Size(6, 26);

  @override
  void paint(
    PaintingContext context,
    Offset center, {
    required Animation<double> activationAnimation,
    required Animation<double> enableAnimation,
    required bool isDiscrete,
    required TextPainter labelPainter,
    required RenderBox parentBox,
    required SliderThemeData sliderTheme,
    required TextDirection textDirection,
    required double value,
    required double textScaleFactor,
    required Size sizeWithOverflow,
  }) {
    final canvas = context.canvas;
    final rrect = RRect.fromRectAndRadius(
      Rect.fromCenter(center: center, width: 5.5, height: 24),
      const Radius.circular(3),
    );
    canvas.drawRRect(
      rrect,
      Paint()..color = sliderTheme.thumbColor ?? Colors.white,
    );
  }
}
