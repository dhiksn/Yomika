import 'package:material_ui/material_ui.dart';

enum ReaderTapZone { left, center, right }

/// Handles 3-zone tap navigation and edge drag threshold calculation.
class ReaderGestureHandler {
  const ReaderGestureHandler._();

  static ReaderTapZone resolveTapZone(double globalDx, double screenWidth) {
    if (screenWidth <= 0) return ReaderTapZone.center;
    final leftThreshold = screenWidth * 0.28;
    final rightThreshold = screenWidth * 0.72;
    if (globalDx < leftThreshold) return ReaderTapZone.left;
    if (globalDx > rightThreshold) return ReaderTapZone.right;
    return ReaderTapZone.center;
  }

  static void handleTap({
    required TapUpDetails details,
    required double screenWidth,
    required bool controlsVisible,
    required bool tapNavigationEnabled,
    required bool isRtl,
    required VoidCallback onToggleControls,
    required VoidCallback onPrevious,
    required VoidCallback onNext,
  }) {
    if (controlsVisible || !tapNavigationEnabled) {
      onToggleControls();
      return;
    }

    final zone = resolveTapZone(details.globalPosition.dx, screenWidth);
    switch (zone) {
      case ReaderTapZone.left:
        if (isRtl) {
          onNext();
        } else {
          onPrevious();
        }
      case ReaderTapZone.right:
        if (isRtl) {
          onPrevious();
        } else {
          onNext();
        }
      case ReaderTapZone.center:
        onToggleControls();
    }
  }
}
