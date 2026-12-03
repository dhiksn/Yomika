import 'package:flutter/material.dart';

/// Smooth scroll physics untuk Webtoon mode — mengimitasi Android SplineOverScroller
/// yang dipakai RecyclerView di Kotatsu Redo.
///
/// Flutter [ClampingScrollSimulation] sudah mengimplementasikan algoritma yang sama
/// dengan Android SplineOverScroller (friction default 0.015 = ViewConfiguration.getScrollFriction()).
/// Physics ini memastikan:
/// - Friction 0.015 (Android default) — tidak terlalu licin, tidak terlalu kaku.
/// - [minFlingVelocity] 50 dp/s sesuai Android MinimumFlingVelocity.
/// - Hard clamp di batas tanpa bounce.
/// - Selama jump/resume, posisi scroll tidak di-override oleh dimension changes.
class WebtoonSmoothScrollPhysics extends ClampingScrollPhysics {
  final bool Function()? isJumpingOrResuming;

  const WebtoonSmoothScrollPhysics({
    super.parent,
    this.isJumpingOrResuming,
  });

  @override
  WebtoonSmoothScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return WebtoonSmoothScrollPhysics(
      parent: buildParent(ancestor),
      isJumpingOrResuming: isJumpingOrResuming,
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (isJumpingOrResuming?.call() == true) {
      if (value < position.minScrollExtent) {
        return value - position.minScrollExtent;
      }
      return 0.0;
    }
    return super.applyBoundaryConditions(position, value);
  }

  @override
  double adjustPositionForNewDimensions({
    required ScrollMetrics oldPosition,
    required ScrollMetrics newPosition,
    required bool isScrolling,
    required double velocity,
  }) {
    if (isJumpingOrResuming?.call() == true) {
      return newPosition.pixels;
    }
    return super.adjustPositionForNewDimensions(
      oldPosition: oldPosition,
      newPosition: newPosition,
      isScrolling: isScrolling,
      velocity: velocity,
    );
  }

  // Android ViewConfiguration.getMinimumFlingVelocity() = 50dp/s — tapi
  // nilai ini terlalu tinggi untuk layar HP yang resolusinya bervariasi.
  // 100 dp/s lebih terasa natural: gesture pendek tidak terpicu fling,
  // tapi swipe yang jelas tetap meluncur dengan baik.
  @override
  double get minFlingVelocity => 100.0;

  @override
  Simulation? createBallisticSimulation(ScrollMetrics position, double velocity) {
    if (isJumpingOrResuming?.call() == true) return null;

    final Tolerance tolerance = toleranceFor(position);

    if (position.outOfRange) {
      return super.createBallisticSimulation(position, velocity);
    }

    if (velocity.abs() < tolerance.velocity) return null;

    // ClampingScrollSimulation dengan friction 0.015 (Android default)
    // menghasilkan deceleration yang identik dengan SplineOverScroller Android.
    return ClampingScrollSimulation(
      position: position.pixels,
      velocity: velocity,
      friction: 0.015,
      tolerance: tolerance,
    );
  }
}
