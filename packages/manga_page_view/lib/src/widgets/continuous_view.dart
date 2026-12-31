import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../manga_page_view.dart';
import '../manga_page_view_controller.dart';
import 'interactive_panel.dart';
import 'page_strip.dart';
import 'viewport_size.dart';

/// Base widget for continuous view
class MangaPageContinuousView extends StatefulWidget {
  const MangaPageContinuousView({
    super.key,
    required this.controller,
    required this.direction,
    required this.options,
    required this.initialPageIndex,
    required this.pageCount,
    required this.pageBuilder,
    this.onPageChange,
    this.onZoomChange,
    this.onProgressChange,
  });

  final MangaPageViewController controller;
  final MangaPageViewDirection direction;
  final MangaPageViewOptions options;
  final int? initialPageIndex;
  final int pageCount;
  final IndexedWidgetBuilder pageBuilder;
  final Function(int index)? onPageChange;
  final Function(double zoomLevel)? onZoomChange;
  final Function(double progress)? onProgressChange;

  @override
  State<MangaPageContinuousView> createState() =>
      _MangaPageContinuousViewState();
}

class _MangaPageContinuousViewState extends State<MangaPageContinuousView> {
  final _interactionPanelKey = GlobalKey<InteractivePanelState>();
  final _stripContainerKey = GlobalKey<PageStripState>();

  double _scrollBoundMin = 0;
  double _scrollBoundMax = 0;
  Offset _currentOffset = Offset.zero;
  int _currentPage = 0;
  late double _currentZoomLevel = widget.options.initialZoomLevel;
  double _lastReportedProgress = -1.0;
  bool _isChangingPage = false;
  int? _pendingResumePage;
  double? _pendingResumeRatio;
  bool _pendingResumeReanchorScheduled = false;

  InteractivePanelState get _panelState => _interactionPanelKey.currentState!;

  PageStripState get _stripState => _stripContainerKey.currentState!;

  Size get _viewportSize => ViewportSize.of(context).value;

  StreamSubscription<ControllerChangeIntent>? _controllerIntentStream;

  @override
  void initState() {
    super.initState();
    _controllerIntentStream = widget.controller.intents.listen(
      _onControllerIntent,
    );
    if (widget.initialPageIndex != null) {
      _goToPage(widget.initialPageIndex!);
    }
  }

  @override
  void didUpdateWidget(covariant MangaPageContinuousView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.direction != oldWidget.direction) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _goToPage(_currentPage);
      });
    }
  }

  @override
  void dispose() {
    _controllerIntentStream?.cancel();
    super.dispose();
  }

  void _onControllerIntent(ControllerChangeIntent intent) {
    switch (intent) {
      case PageChangeIntent(:final index, :final duration, :final curve):
        _clearPendingResume();
        if (duration > Duration.zero) {
          _animateToPage(index, duration, curve);
        } else {
          _goToPage(index);
        }
      case PageWithRatioIntent(
          :final index,
          :final intraPageRatio,
          :final duration,
          :final curve,
        ):
        _pendingResumePage = index;
        _pendingResumeRatio = intraPageRatio;
        if (duration > Duration.zero) {
          _animateToPage(index, duration, curve, intraPageRatio: intraPageRatio);
        } else {
          _goToPage(index, intraPageRatio: intraPageRatio);
        }
      case ProgressChangeIntent(:final progress, :final duration, :final curve):
        _clearPendingResume();
        final targetOffset = progressToOffset(progress);
        if (duration > Duration.zero) {
          _panelState.animateToOffset(
            targetOffset,
            duration,
            curve,
            onEnd: _onPageChangeEnd,
          );
        } else {
          _panelState.jumpToOffset(targetOffset);
        }
      case ZoomChangeIntent(:final zoomLevel, :final duration, :final curve):
        if (duration > Duration.zero) {
          _panelState.animateZoomTo(zoomLevel, duration, curve);
        } else {
          _panelState.zoomTo(zoomLevel);
        }
      case ScrollDeltaChangeIntent(:final delta, :final duration, :final curve):
        _clearPendingResume();
        final targetOffset = _scrollBy(delta);
        if (duration > Duration.zero) {
          _panelState.animateToOffset(
            targetOffset,
            duration,
            curve,
            onEnd: _onPageChangeEnd,
          );
        } else {
          _panelState.jumpToOffset(targetOffset);
        }
    }
  }

  Offset _getPageJumpOffset(Rect pageBounds) {
    final viewport = _viewportSize;
    final padding = (viewport / 2) * (1 - 1 / _currentZoomLevel);

    final bounds = Rect.fromLTRB(
      pageBounds.left - padding.width,
      pageBounds.top - padding.height,
      pageBounds.right + padding.width,
      pageBounds.bottom + padding.height,
    );

    final gravity = widget.options.pageJumpGravity;
    final viewportCenter = viewport.center(Offset.zero);

    return switch (widget.direction) {
      MangaPageViewDirection.down => gravity.select(
          start: bounds.topCenter,
          center: bounds.center.translate(0, -viewportCenter.dy),
          end: bounds.bottomCenter.translate(0, -viewport.height),
        ),
      MangaPageViewDirection.up => gravity.select(
          start: bounds.bottomCenter,
          center: bounds.center.translate(0, viewportCenter.dy),
          end: bounds.topCenter.translate(0, viewport.height),
        ),
      MangaPageViewDirection.right => gravity.select(
          start: bounds.centerLeft,
          center: bounds.center.translate(-viewportCenter.dx, 0),
          end: bounds.centerRight.translate(-viewport.width, 0),
        ),
      MangaPageViewDirection.left => gravity.select(
          start: bounds.centerRight,
          center: bounds.center.translate(viewportCenter.dx, 0),
          end: bounds.centerLeft.translate(viewport.width, 0),
        ),
    };
  }

  void _clearPendingResume() {
    _pendingResumePage = null;
    _pendingResumeRatio = null;
  }

  void _goToPage(int pageIndex, {double? intraPageRatio}) {
    _isChangingPage = true;

    // Early callback
    _doPageChangeCallback(pageIndex);

    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final pageRect = _stripState.pageBounds[pageIndex];
      final targetOffset = intraPageRatio != null
          ? _applyIntraPageRatio(
              _getPageJumpOffset(pageRect),
              pageRect,
              intraPageRatio,
            )
          : _getPageJumpOffset(pageRect);
      _panelState.jumpToOffsetImmediate(targetOffset);
      _onPageChangeEnd();
    });
  }

  void _handlePageSizeChanged(int index, Rect oldBounds, Rect newBounds) {
    if (_isChangingPage) return;

    // If the target page of an intraPageRatio resume finishes decoding/slicing
    // and changes height (e.g. placeholder 261px -> real webtoon 18,361px),
    // re-apply the saved intraPageRatio immediately using the real bounds.
    if (_pendingResumePage == index && _pendingResumeRatio != null) {
      final ratio = _pendingResumeRatio!;
      final baseOffset = _getPageJumpOffset(newBounds);
      final targetOffset = _applyIntraPageRatio(baseOffset, newBounds, ratio);
      final delta = targetOffset - _panelState.offset;
      if (delta != Offset.zero) {
        _panelState.accumulateAnchorDelta(delta);
      }
      if (!_pendingResumeReanchorScheduled) {
        _pendingResumeReanchorScheduled = true;
        SchedulerBinding.instance.addPostFrameCallback((_) {
          _pendingResumeReanchorScheduled = false;
          if (!mounted ||
              _pendingResumePage != index ||
              _pendingResumeRatio == null) {
            return;
          }
          final latestRect = _stripState.pageBounds[index];
          final latestTarget = _applyIntraPageRatio(
            _getPageJumpOffset(latestRect),
            latestRect,
            _pendingResumeRatio!,
          );
          _panelState.jumpToOffsetImmediate(latestTarget);
          _updatePageDisplay();
        });
      }
      return;
    }

    Offset delta = Offset.zero;
    if (widget.direction == MangaPageViewDirection.down &&
        index < _currentPage) {
      delta = Offset(0, newBounds.height - oldBounds.height);
    } else if (widget.direction == MangaPageViewDirection.right &&
        index < _currentPage) {
      delta = Offset(newBounds.width - oldBounds.width, 0);
    } else if (widget.direction == MangaPageViewDirection.up &&
        index < _currentPage) {
      delta = Offset(0, -(newBounds.height - oldBounds.height));
    } else if (widget.direction == MangaPageViewDirection.left &&
        index < _currentPage) {
      delta = Offset(-(newBounds.width - oldBounds.width), 0);
    }
    if (delta == Offset.zero) return;

    _panelState.accumulateAnchorDelta(delta);
  }

  void _onPageChangeEnd() {
    _isChangingPage = false;
    _updatePageDisplay();
  }

  void _animateToPage(
    int pageIndex,
    Duration duration,
    Curve curve, {
    double? intraPageRatio,
  }) {
    _isChangingPage = true;

    // Early callback
    _doPageChangeCallback(pageIndex);

    final pageRect = _stripState.pageBounds[pageIndex];
    final targetOffset = intraPageRatio != null
        ? _applyIntraPageRatio(
            _getPageJumpOffset(pageRect),
            pageRect,
            intraPageRatio,
          )
        : _getPageJumpOffset(pageRect);
    _panelState.animateToOffset(
      targetOffset,
      duration,
      curve,
      onEnd: _onPageChangeEnd,
    );
  }

  Offset _applyIntraPageRatio(
    Offset baseOffset,
    Rect pageRect,
    double intraPageRatio,
  ) {
    final ratio = intraPageRatio.clamp(0.0, 1.0);
    final viewportCenter = _viewportSize.center(Offset.zero);
    return switch (widget.direction) {
      MangaPageViewDirection.down => Offset(
          baseOffset.dx,
          pageRect.top + pageRect.height * ratio - viewportCenter.dy,
        ),
      MangaPageViewDirection.up => Offset(
          baseOffset.dx,
          pageRect.bottom - pageRect.height * ratio - viewportCenter.dy,
        ),
      MangaPageViewDirection.right => Offset(
          pageRect.left + pageRect.width * ratio - viewportCenter.dx,
          baseOffset.dy,
        ),
      MangaPageViewDirection.left => Offset(
          pageRect.right - pageRect.width * ratio - viewportCenter.dx,
          baseOffset.dy,
        ),
    };
  }

  Offset _scrollBy(double delta) {
    final currentOffset = _panelState.offset;
    final scrollableRegion = _panelState.scrollableRegion;
    final Offset newOffset;

    switch (widget.direction) {
      case MangaPageViewDirection.down:
        newOffset = Offset(
          currentOffset.dx,
          (currentOffset.dy + delta).clamp(
            scrollableRegion.top,
            scrollableRegion.bottom,
          ),
        );
        break;
      case MangaPageViewDirection.up:
        newOffset = Offset(
          currentOffset.dx,
          (currentOffset.dy - delta).clamp(
            scrollableRegion.bottom,
            scrollableRegion.top,
          ),
        );
        break;
      case MangaPageViewDirection.right:
        newOffset = Offset(
          (currentOffset.dx + delta).clamp(
            scrollableRegion.left,
            scrollableRegion.right,
          ),
          currentOffset.dy,
        );
        break;
      case MangaPageViewDirection.left:
        newOffset = Offset(
          (currentOffset.dx - delta).clamp(
            scrollableRegion.right,
            scrollableRegion.left,
          ),
          currentOffset.dy,
        );
        break;
    }
    return newOffset;
  }

  void _syncScrollBounds() {
    final scrollableRegion = _panelState.scrollableRegion;
    switch (widget.direction) {
      case MangaPageViewDirection.up:
        _scrollBoundMin = scrollableRegion.bottom;
        _scrollBoundMax = scrollableRegion.top;
      case MangaPageViewDirection.down:
        _scrollBoundMin = scrollableRegion.top;
        _scrollBoundMax = scrollableRegion.bottom;
      case MangaPageViewDirection.left:
        _scrollBoundMin = scrollableRegion.right;
        _scrollBoundMax = scrollableRegion.left;
      case MangaPageViewDirection.right:
        _scrollBoundMin = scrollableRegion.left;
        _scrollBoundMax = scrollableRegion.right;
    }
  }

  void _onScroll(Offset offset, double zoomLevel) {
    _syncScrollBounds();

    _currentOffset = offset;

    if (zoomLevel != _currentZoomLevel) {
      _currentZoomLevel = zoomLevel;
      widget.onZoomChange?.call(
        zoomLevel.clamp(
          widget.options.minZoomLevel,
          widget.options.maxZoomLevel,
        ),
      );
    }

    if (!_isChangingPage) {
      _updatePageDisplay();
    }
  }

  void _updatePageDisplay() {
    final viewRegion = _computeVisibleWindow(
      _currentOffset,
      _currentZoomLevel,
      _viewportSize,
    );
    if (!viewRegion.isEmpty) {
      _stripState.glance(viewRegion);
      _updatePageIndex(viewRegion);
      _updateIntraPageRatio();
    }
    final fraction = _offsetToFraction(_currentOffset);
    if ((_lastReportedProgress - fraction).abs() >= 0.0005 ||
        fraction == 0.0 ||
        fraction == 1.0) {
      _lastReportedProgress = fraction;
      widget.onProgressChange?.call(fraction);
    }
  }

  void _updateIntraPageRatio() {
    final bounds = _stripState.pageBounds;
    if (_currentPage < 0 || _currentPage >= bounds.length) return;
    final b = bounds[_currentPage];
    final viewportCenter = _viewportSize.center(Offset.zero);
    final ratio = switch (widget.direction) {
      MangaPageViewDirection.down => b.height > 0
          ? (_currentOffset.dy + viewportCenter.dy - b.top) / b.height
          : 0.0,
      MangaPageViewDirection.up => b.height > 0
          ? (b.bottom - (_currentOffset.dy + viewportCenter.dy)) / b.height
          : 0.0,
      MangaPageViewDirection.right => b.width > 0
          ? (_currentOffset.dx + viewportCenter.dx - b.left) / b.width
          : 0.0,
      MangaPageViewDirection.left => b.width > 0
          ? (b.right - (_currentOffset.dx + viewportCenter.dx)) / b.width
          : 0.0,
    };
    widget.controller.currentIntraPageRatio = ratio.clamp(0.0, 1.0);
  }

  void _updatePageIndex(Rect viewRegion) {
    final bounds = _stripState.pageBounds;
    final gravity = widget.options.pageSenseGravity;

    final screenEdge = switch (widget.direction) {
      MangaPageViewDirection.down => gravity.select(
          start: viewRegion.top,
          center: viewRegion.center.dy,
          end: viewRegion.bottom,
        ),
      MangaPageViewDirection.up => gravity.select(
          start: -viewRegion.bottom,
          center: -viewRegion.center.dy,
          end: -viewRegion.top,
        ),
      MangaPageViewDirection.left => gravity.select(
          start: -viewRegion.right,
          center: -viewRegion.center.dx,
          end: -viewRegion.left,
        ),
      MangaPageViewDirection.right => gravity.select(
          start: viewRegion.left,
          center: viewRegion.center.dx,
          end: viewRegion.right,
        ),
    };
    final pageEdge = switch (widget.direction) {
      MangaPageViewDirection.down => (Rect b) => b.top,
      MangaPageViewDirection.up => (Rect b) => -b.bottom,
      MangaPageViewDirection.left => (Rect b) => -b.right,
      MangaPageViewDirection.right => (Rect b) => b.left,
    };

    int checkIndex = -1;
    final differenceTolerance = 20;

    for (int i = 0; i < widget.pageCount; i++) {
      if (pageEdge(bounds[i]) - screenEdge > differenceTolerance) {
        break;
      }
      checkIndex += 1;
    }

    final pageIndex = checkIndex.clamp(0, widget.pageCount - 1);

    if (!_isChangingPage && _currentPage != pageIndex) {
      _doPageChangeCallback(pageIndex);
    }
  }

  void _doPageChangeCallback(int pageIndex) {
    widget.onPageChange?.call(pageIndex);
    _currentPage = pageIndex;
  }

  double _offsetToFraction(Offset offset) {
    final double current;
    final double min;
    final double max;

    switch (widget.direction) {
      case MangaPageViewDirection.up:
        current = offset.dy;
        min = _scrollBoundMax;
        max = _scrollBoundMin;
        break;
      case MangaPageViewDirection.down:
        current = offset.dy;
        min = _scrollBoundMin;
        max = _scrollBoundMax;
        break;
      case MangaPageViewDirection.left:
        current = offset.dx;
        min = _scrollBoundMax;
        max = _scrollBoundMin;
        break;
      case MangaPageViewDirection.right:
        current = offset.dx;
        min = _scrollBoundMin;
        max = _scrollBoundMax;
        break;
    }
    if (max - min == 0) {
      return 0;
    }
    return ((current - min) / (max - min)).clamp(0, 1);
  }

  Offset progressToOffset(double fraction) {
    _syncScrollBounds();
    final double target;
    final double min;
    final double max;

    switch (widget.direction) {
      case MangaPageViewDirection.up:
      case MangaPageViewDirection.left:
        min = _scrollBoundMax;
        max = _scrollBoundMin;
        break;
      case MangaPageViewDirection.down:
      case MangaPageViewDirection.right:
        min = _scrollBoundMin;
        max = _scrollBoundMax;
        break;
    }
    target = min + (max - min) * fraction;

    return switch (widget.direction) {
      MangaPageViewDirection.up ||
      MangaPageViewDirection.down =>
        Offset(_currentOffset.dx, target),
      MangaPageViewDirection.left ||
      MangaPageViewDirection.right =>
        Offset(target, _currentOffset.dy),
    };
  }

  Rect _computeVisibleWindow(
    Offset offset,
    double zoomLevel,
    Size viewportSize,
  ) {
    final viewportCenter = viewportSize.center(Offset.zero);
    final worldCenter = offset + viewportCenter;

    final halfSizeInWorld = Offset(
      viewportSize.width / zoomLevel / 2,
      viewportSize.height / zoomLevel / 2,
    );

    final topLeft = worldCenter - halfSizeInWorld;
    final size = viewportSize / zoomLevel;

    final visibleRect = topLeft & size;

    // Adjust window on left and up direction mode
    return switch (widget.direction) {
      MangaPageViewDirection.up => visibleRect.translate(
          0,
          -viewportSize.height,
        ),
      MangaPageViewDirection.down => visibleRect,
      MangaPageViewDirection.left => visibleRect.translate(
          -viewportSize.width,
          0,
        ),
      MangaPageViewDirection.right => visibleRect,
    };
  }

  @override
  Widget build(BuildContext context) {
    return InteractivePanel(
      key: _interactionPanelKey,
      initialZoomLevel: widget.options.initialZoomLevel,
      initialFadeInDuration: widget.options.initialFadeInDuration,
      initialFadeInCurve: widget.options.initialFadeInCurve,
      minZoomLevel: widget.options.minZoomLevel,
      maxZoomLevel: widget.options.maxZoomLevel,
      presetZoomLevels: widget.options.presetZoomLevels,
      zoomOnFocalPoint: widget.options.zoomOnFocalPoint,
      zoomOvershoot: widget.options.zoomOvershoot,
      verticalOverscroll: widget.direction.isVertical &&
              widget.options.mainAxisOverscroll ||
          widget.direction.isHorizontal && widget.options.crossAxisOverscroll,
      horizontalOverscroll:
          widget.direction.isHorizontal && widget.options.mainAxisOverscroll ||
              widget.direction.isVertical && widget.options.crossAxisOverscroll,
      anchor: switch (widget.direction) {
        MangaPageViewDirection.down => MangaPageViewEdge.top,
        MangaPageViewDirection.right => MangaPageViewEdge.left,
        MangaPageViewDirection.up => MangaPageViewEdge.bottom,
        MangaPageViewDirection.left => MangaPageViewEdge.right,
      },
      panCheckAxis: widget.direction.axis,
      onScroll: _onScroll,
      onUserInteraction: _clearPendingResume,
      child: PageStrip(
        key: _stripContainerKey,
        direction: widget.direction,
        padding: widget.options.padding,
        spacing: widget.options.spacing,
        initialPageSize: widget.options.initialPageSize,
        precacheAhead: widget.options.precacheAhead,
        precacheBehind: widget.options.precacheBehind,
        widthLimit: widget.options.pageWidthLimit,
        heightLimit: widget.options.pageHeightLimit,
        pageCount: widget.pageCount,
        pageBuilder: widget.pageBuilder,
        onPageSizeChanged: _handlePageSizeChanged,
      ),
    );
  }
}
