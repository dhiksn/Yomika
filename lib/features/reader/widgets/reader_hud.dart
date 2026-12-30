import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';

/// Minimalist, low-opacity HUD displayed when reader controls are hidden.
class ReaderHud extends StatelessWidget {
  final int chapterPosition;
  final int totalChapters;
  final int currentPage;
  final int totalPages;
  final ValueListenable<double> progressListenable;
  final ValueListenable<String> timeListenable;
  final ValueListenable<int?> batteryListenable;

  const ReaderHud({
    super.key,
    required this.chapterPosition,
    required this.totalChapters,
    required this.currentPage,
    required this.totalPages,
    required this.progressListenable,
    required this.timeListenable,
    required this.batteryListenable,
  });

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.viewPaddingOf(context).top;

    return Positioned(
      top: topPad + 6,
      left: 12,
      right: 12,
      child: IgnorePointer(
        child: RepaintBoundary(
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              // Left: Bab X/Y, Hlm. A/B, %
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.34),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: ValueListenableBuilder<double>(
                    valueListenable: progressListenable,
                    builder: (_, progress, _) {
                      final pct = (progress.clamp(0.0, 1.0) * 100).round();
                      return Text(
                        totalChapters > 0
                            ? 'Bab $chapterPosition/$totalChapters  •  Hlm. $currentPage/$totalPages  •  $pct%'
                            : 'Hlm. $currentPage/$totalPages  •  $pct%',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Color(0xB8FFFFFF),
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                          shadows: [
                            Shadow(color: Color(0xA0000000), blurRadius: 4),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(width: 8),

              // Right: Battery & Device Clock
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.34),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    ValueListenableBuilder<int?>(
                      valueListenable: batteryListenable,
                      builder: (_, level, _) {
                        if (level == null) return const SizedBox.shrink();
                        final icon = level <= 15
                            ? Icons.battery_1_bar_rounded
                            : level <= 50
                                ? Icons.battery_4_bar_rounded
                                : Icons.battery_full_rounded;
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(icon, size: 13, color: const Color(0xB8FFFFFF)),
                            const SizedBox(width: 3),
                            Text(
                              '$level%',
                              style: const TextStyle(
                                color: Color(0xB8FFFFFF),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                            const SizedBox(width: 8),
                          ],
                        );
                      },
                    ),
                    ValueListenableBuilder<String>(
                      valueListenable: timeListenable,
                      builder: (_, time, _) => Text(
                        time,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11.5,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
