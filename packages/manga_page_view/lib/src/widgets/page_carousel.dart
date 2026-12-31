import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';

import '../../manga_page_view.dart';
import '../utils.dart';
import 'interactive_panel.dart';
import 'viewport_size.dart';

const flingVelocityThreshold = 300;

/// Notification that indicates scrolling attempt already reaches
/// either start or end of the page and cannot go further
class PageCarouselReachingEdgeNotification extends Notification {
  const PageCarouselReachingEdgeNotification();
}

/// Widget that lays its page on book-like view. One page is visible on the screen at a time
/// Used on paged mode
class PageCarousel extends StatefulWidget {
  const PageCarousel({
    super.key,
    this.initialIndex = 0,
    required this.itemCount,
    required this.itemBuilder,
    required this.direction,
    required this.onPageChange,
    this.precacheAhead = 3,
    this.precacheBehind = 3,
  });

  final int initialIndex;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final MangaPageViewDirection direction;
  final Function(int index)? onPageChange;
  final int precacheAhead;
  final int precacheBehind;

  @override
  State<PageCarousel> createState() => PageCarouselState();
}

class PageCarouselState extends State<PageCarousel>
    with SingleTickerProviderStateMixin {
  late Map<int, Widget> _loadedWidgets = {};

  late final _scrollProgress = ValueNotifier(0.0);
  late final AnimationController _snapAnimation;
  VoidCallback? _snapAnimationUpdateListener;

  late int _currentIndex = widget.initialIndex;
  bool _canMove = false;
  bool _panLocked = false;

  Size get _viewportSize => ViewportSize.of(context).value;
  VelocityTracker? _velocityTracker;

  @override
  void initState() {
    super.initState();
    _snapAnimation = AnimationController(vsync: this);
    _snapAnimation.addListener(_onSnapAnimationUpdate);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _updatePageContents();
  }

  @override
  void didUpdateWidget(covariant PageCarousel oldWidget) {
    super.didUpdateWidget(oldWidget);

    if (widget.direction != oldWidget.direction) {
      _loadedWidgets = {};
      _updatePageContents(forceRebuild: true);
      return;
    }
    _updatePageContents();
  }

  @override
  void dispose() {
    _snapAnimation.removeListener(_onSnapAnimationUpdate);
    _snapAnimation.dispose();
    _scrollProgress.dispose();
    super.dispose();
  }

  void jumpToPage(int newIndex) {
    _snapAnimation.stop();
    _snapAnimationUpdateListener = null;
    _scrollProgress.value = 0.0;
    _canMove = false;
    _panLocked = false;
    _currentIndex = newIndex.clamp(0, widget.itemCount - 1);
    widget.onPageChange?.call(_currentIndex);
    _updatePageContents();
  }

  void animateToPage(int newIndex, Duration duration, Curve curve) {
    if (newIndex == _currentIndex ||
        newIndex < 0 ||
        newIndex >= widget.itemCount) {
      return;
    }

    _snapAnimation.stop();
    // Early callback
    widget.onPageChange?.call(newIndex);

    final difference = newIndex - _currentIndex;

    final snapTween = Tween<double>(
      begin: _scrollProgress.value,
      end: difference.toDouble(),
    ).animate(CurvedAnimation(parent: _snapAnimation, curve: curve));

    _snapAnimationUpdateListener = () {
      _scrollProgress.value = snapTween.value;
      if (_snapAnimation.isCompleted) {
        _afterSnap();
      }
    };

    _snapAnimation
      ..duration = duration
      ..forward(from: 0);
  }

  void _onSnapAnimationUpdate() {
    _snapAnimationUpdateListener?.call();
  }

  void _updatePageContents({bool forceRebuild = false}) {
    final newLoadedWidgets = <int, Widget>{};

    newLoadedWidgets[_currentIndex] = _loadedWidgets[_currentIndex] ??
        widget.itemBuilder(context, _currentIndex);

    for (int i = 1; i <= widget.precacheBehind; i++) {
      final previousIndex = _currentIndex - i;
      if (previousIndex >= 0) {
        newLoadedWidgets[previousIndex] = _loadedWidgets[previousIndex] ??
            widget.itemBuilder(context, previousIndex);
      }
    }
    for (int i = 1; i <= widget.precacheAhead; i++) {
      final nextIndex = _currentIndex + i;
      if (nextIndex < widget.itemCount) {
        newLoadedWidgets[nextIndex] =
            _loadedWidgets[nextIndex] ?? widget.itemBuilder(context, nextIndex);
      }
    }

    var changed = forceRebuild ||
        newLoadedWidgets.length != _loadedWidgets.length;
    if (!changed) {
      for (final key in newLoadedWidgets.keys) {
        if (!_loadedWidgets.containsKey(key)) {
          changed = true;
          break;
        }
      }
    }

    if (!changed) return;
    setState(() {
      _loadedWidgets = newLoadedWidgets;
    });
  }

  void _updatePan(Offset delta) {
    if (_panLocked) return;

    final double deltaValue;
    final double fullScrollSize;
    if (widget.direction.isHorizontal) {
      deltaValue = delta.dx;
      fullScrollSize = _viewportSize.width;
    } else {
      deltaValue = delta.dy;
      fullScrollSize = _viewportSize.height;
    }
    final reverseFactor = widget.direction.isReverse ? -1 : 1;

    double progress =
        _scrollProgress.value - (deltaValue / fullScrollSize) * reverseFactor;

    // Check if on edge
    if (_currentIndex == 0 && progress < 0 ||
        _currentIndex == widget.itemCount - 1 && progress > 0) {
      const PageCarouselReachingEdgeNotification().dispatch(context);
      _panLocked = true;
      progress = 0;
    }

    _scrollProgress.value = progress.clamp(-1.0, 1.0);
  }

  void _snapToNearest(Velocity flingVelocity) {
    _canMove = false;
    _panLocked = false;

    final scrollProgress = _scrollProgress.value;
    if (scrollProgress.abs() < 0.001) {
      _scrollProgress.value = 0.0;
      return;
    }

    final reverseFactor = widget.direction.isReverse ? -1 : 1;
    final rawVelocity = widget.direction.isHorizontal
        ? flingVelocity.pixelsPerSecond.dx
        : flingVelocity.pixelsPerSecond.dy;
    // Positive progressVelocity moves forward (next page), matching scrollProgress.
    final progressVelocity = -rawVelocity * reverseFactor;

    final moreThanHalf = scrollProgress.abs() > 0.35;
    final isFlinging = progressVelocity.abs() > flingVelocityThreshold;
    final step = isFlinging
        ? progressVelocity.sign.toInt()
        : (moreThanHalf ? scrollProgress.sign.toInt() : 0);

    final targetIndex = _currentIndex + step;
    final canMoveToTarget =
        step != 0 && targetIndex >= 0 && targetIndex < widget.itemCount;

    final target = canMoveToTarget ? step.toDouble() : 0.0;
    final remainingDistance = (target - scrollProgress).abs();
    final durationMs = (160 + remainingDistance * 120).round().clamp(140, 260);

    _snapAnimation.stop();
    final snapTween = Tween<double>(
      begin: scrollProgress,
      end: target,
    ).animate(
      CurvedAnimation(parent: _snapAnimation, curve: Curves.easeOutCubic),
    );

    _snapAnimationUpdateListener = () {
      _scrollProgress.value = snapTween.value;
      if (_snapAnimation.isCompleted) _afterSnap();
    };

    _snapAnimation
      ..duration = Duration(milliseconds: durationMs)
      ..forward(from: 0);
  }

  void _afterSnap() {
    _snapAnimationUpdateListener = null;
    final progress = _scrollProgress.value;
    final deltaIndex = progress.round();

    _currentIndex = (_currentIndex + deltaIndex).clamp(0, widget.itemCount - 1);
    // Reset progress BEFORE setState so the newly active page is never rendered
    // shifted off-screen for a single frame (which caused black flicker).
    _scrollProgress.value = 0.0;
    _updatePageContents();
    widget.onPageChange?.call(_currentIndex);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        if (!GestureUtils.isPrimaryPointer(event)) return;

        if (_snapAnimation.isAnimating) {
          _snapAnimation.stop();
          _snapAnimationUpdateListener = null;
          // Commit a nearly-finished snap immediately so consecutive swipes
          // start cleanly from the settled page.
          final p = _scrollProgress.value;
          if (p.abs() > 0.5) {
            _currentIndex =
                (_currentIndex + p.sign.toInt()).clamp(0, widget.itemCount - 1);
            _scrollProgress.value = 0.0;
            _updatePageContents();
            widget.onPageChange?.call(_currentIndex);
          }
        }
        _velocityTracker = VelocityTracker.withKind(event.kind)
          ..addPosition(event.timeStamp, event.localPosition);
      },
      onPointerMove: (event) {
        if (!GestureUtils.isPrimaryPointer(event)) return;
        if (!_canMove) return;

        _velocityTracker?.addPosition(event.timeStamp, event.localPosition);
        _updatePan(event.localDelta);
      },
      onPointerUp: (event) {
        if (!GestureUtils.isPrimaryPointer(event)) return;

        _snapToNearest(_velocityTracker?.getVelocity() ?? Velocity.zero);
        _velocityTracker = null;
      },
      onPointerCancel: (event) {
        if (!GestureUtils.isPrimaryPointer(event)) return;

        _snapToNearest(Velocity.zero);
        _velocityTracker = null;
      },
      // Trackpad
      onPointerPanZoomStart: (event) {
        _velocityTracker = VelocityTracker.withKind(event.kind);
      },
      onPointerPanZoomUpdate: (event) {
        _velocityTracker?.addPosition(event.timeStamp, event.pan);
        _updatePan(event.panDelta);
      },
      onPointerPanZoomEnd: (event) {
        _snapToNearest(_velocityTracker!.getVelocity());
      },
      child: NotificationListener(
        onNotification: (event) {
          if (event is InteractivePanelReachingEdgeNotification) {
            _canMove = true;
            return true;
          }
          return false;
        },
        child: ValueListenableBuilder(
          valueListenable: _scrollProgress,
          builder: (context, progress, child) {
            final double scrollSize;

            if (widget.direction.isHorizontal) {
              scrollSize = _viewportSize.width;
            } else {
              scrollSize = _viewportSize.height;
            }
            final reverseFactor = widget.direction.isReverse ? -1 : 1;

            return Stack(
              children: [
                for (final item in _loadedWidgets.entries)
                  Offstage(
                    key: ValueKey(item.key),
                    offstage: (item.key - _currentIndex - progress).abs() >= 1.02,
                    child: Transform.translate(
                      offset: Offset(
                        widget.direction.isHorizontal
                            ? (item.key - _currentIndex - progress) *
                                scrollSize *
                                reverseFactor
                            : 0,
                        widget.direction.isVertical
                            ? (item.key - _currentIndex - progress) *
                                scrollSize *
                                reverseFactor
                            : 0,
                      ),
                      child: TickerMode(
                        enabled: item.key == _currentIndex,
                        child: RepaintBoundary(
                          child: item.value,
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
      ),
    );
  }
}
