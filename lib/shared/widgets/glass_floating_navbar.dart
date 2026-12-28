import 'dart:math' as math;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/providers/glass_effects_provider.dart';
import 'floating_navbar.dart' show FloatingNavbarItem;

enum _NavItemAnimation { history, favorites, explore, feed }

/// Versi kaca dari FloatingNavbar. Perilaku eksternal (item, indeks aktif,
/// callback tap, badge, label, ikon SVG, dan sembunyi saat search) sama dengan
/// FloatingNavbar lama; animasi ikon per tab juga dipertahankan.
class GlassFloatingNavbar extends StatefulWidget {
  final int currentIndex;
  final ValueChanged<int> onTap;
  final List<FloatingNavbarItem> items;
  final bool showLabels;
  final bool isFloating;
  final ValueNotifier<bool>? searchOpenNotifier;

  const GlassFloatingNavbar({
    super.key,
    required this.currentIndex,
    required this.onTap,
    required this.items,
    this.showLabels = true,
    this.isFloating = true,
    this.searchOpenNotifier,
  });

  @override
  State<GlassFloatingNavbar> createState() => _GlassFloatingNavbarState();
}

class _GlassFloatingNavbarState extends State<GlassFloatingNavbar>
    with TickerProviderStateMixin {
  late List<AnimationController> _tapControllers;

  late AnimationController _slideController;
  late Animation<Offset> _slideAnimation;

  static const _animDuration = Duration(milliseconds: 700);
  static const _slideHideDuration = Duration(milliseconds: 175);
  static const _slideShowDuration = Duration(milliseconds: 225);

  _NavItemAnimation _animTypeFor(int index) {
    switch (index) {
      case 0:
        return _NavItemAnimation.history;
      case 1:
        return _NavItemAnimation.favorites;
      case 2:
        return _NavItemAnimation.explore;
      default:
        return _NavItemAnimation.feed;
    }
  }

  @override
  void initState() {
    super.initState();
    _tapControllers = List.generate(
      widget.items.length,
      (_) => AnimationController(vsync: this, duration: _animDuration),
    );
    _slideController = AnimationController(
      vsync: this,
      duration: _slideHideDuration,
    );
    _slideAnimation = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(0, 1.5),
    ).animate(
      CurvedAnimation(parent: _slideController, curve: Curves.easeIn),
    );
    widget.searchOpenNotifier?.addListener(_onSearchOpenChanged);
  }

  void _onSearchOpenChanged() {
    final isOpen = widget.searchOpenNotifier?.value ?? false;
    if (isOpen) {
      _slideController.duration = _slideHideDuration;
      _slideController.animateTo(1.0, curve: Curves.easeIn);
    } else {
      _slideController.duration = _slideShowDuration;
      _slideController.animateTo(0.0, curve: Curves.decelerate);
    }
  }

  @override
  void didUpdateWidget(GlassFloatingNavbar old) {
    super.didUpdateWidget(old);
    if (old.currentIndex != widget.currentIndex) {
      if (widget.currentIndex >= 0 &&
          widget.currentIndex < _tapControllers.length) {
        _tapControllers[widget.currentIndex].forward(from: 0);
      }
    }
    if (old.searchOpenNotifier != widget.searchOpenNotifier) {
      old.searchOpenNotifier?.removeListener(_onSearchOpenChanged);
      widget.searchOpenNotifier?.addListener(_onSearchOpenChanged);
    }
  }

  @override
  void dispose() {
    widget.searchOpenNotifier?.removeListener(_onSearchOpenChanged);
    _slideController.dispose();
    for (final c in _tapControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _handleTabSelected(int index) {
    widget.onTap(index);
    if (index == widget.currentIndex &&
        index >= 0 &&
        index < _tapControllers.length) {
      _tapControllers[index].forward(from: 0);
    }
  }

  Widget _buildHistoryAnim(int index, Widget iconWidget) {
    final ctrl = _tapControllers[index];
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) {
        final angle = -(Curves.easeInOut.transform(ctrl.value) * 2 * math.pi);
        return Transform.rotate(angle: angle, child: child);
      },
      child: iconWidget,
    );
  }

  Widget _buildFavoritesAnim(int index, Widget iconWidget) {
    final ctrl = _tapControllers[index];
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) {
        final t = ctrl.value;
        double scale;
        if (t < 0.20) {
          scale = 1.00 + 0.35 * (t / 0.20);
        } else if (t < 0.35) {
          scale = 1.35 - 0.20 * ((t - 0.20) / 0.15);
        } else if (t < 0.50) {
          scale = 1.15 + 0.20 * ((t - 0.35) / 0.15);
        } else if (t < 0.65) {
          scale = 1.35 - 0.35 * ((t - 0.50) / 0.15);
        } else {
          scale = 1.00;
        }
        return Transform.scale(scale: scale, child: child);
      },
      child: iconWidget,
    );
  }

  Widget _buildExploreAnim(int index, Widget iconWidget) {
    final ctrl = _tapControllers[index];
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) {
        final angle = Curves.elasticOut.transform(ctrl.value) * 2 * math.pi;
        return Transform.rotate(angle: angle, child: child);
      },
      child: iconWidget,
    );
  }

  Widget _buildFeedAnim(
    int index,
    Color iconColor,
    IconData iconData,
    int badgeCount,
  ) {
    final ctrl = _tapControllers[index];
    return AnimatedBuilder(
      animation: ctrl,
      builder: (_, child) {
        final p = ctrl.value;
        final staticIcon = Badge(
          isLabelVisible: badgeCount > 0,
          label: Text(
            badgeCount > 99 ? '+99' : '+$badgeCount',
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
          ),
          child: Icon(iconData, size: 22, color: iconColor),
        );
        if (p == 0.0) return staticIcon;
        return Badge(
          isLabelVisible: badgeCount > 0,
          label: Text(
            badgeCount > 99 ? '+99' : '+$badgeCount',
            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
          ),
          child: SizedBox(
            width: 22,
            height: 22,
            child: CustomPaint(
              painter: _SignalBuildPainter(progress: p, color: iconColor),
            ),
          ),
        );
      },
    );
  }

  Widget _wrapWithAnim(
    int index,
    Widget iconWidget,
    Color iconColor,
    IconData iconData,
    int badgeCount,
  ) {
    switch (_animTypeFor(index)) {
      case _NavItemAnimation.history:
        return _buildHistoryAnim(index, iconWidget);
      case _NavItemAnimation.favorites:
        return _buildFavoritesAnim(index, iconWidget);
      case _NavItemAnimation.explore:
        return _buildExploreAnim(index, iconWidget);
      case _NavItemAnimation.feed:
        return _buildFeedAnim(index, iconColor, iconData, badgeCount);
    }
  }

  Widget _buildTabItem(
    int index, {
    required bool selected,
    required Color selectedColor,
    required Color unselectedColor,
  }) {
    final item = widget.items[index];
    final color = selected ? selectedColor : unselectedColor;
    final iconData = selected ? item.activeIcon : item.icon;
    Widget iconWidget;
    if (item.svgAsset != null) {
      iconWidget = SvgPicture.asset(
        item.svgAsset!,
        width: 20,
        height: 20,
        colorFilter: ColorFilter.mode(color, BlendMode.srcIn),
      );
    } else {
      iconWidget = Badge(
        isLabelVisible: item.badgeCount > 0,
        label: Text(
          item.badgeCount > 99 ? '+99' : '+${item.badgeCount}',
          style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
        ),
        child: Icon(iconData, size: 22, color: color),
      );
    }
    final animatedIcon = _wrapWithAnim(
      index,
      iconWidget,
      color,
      iconData,
      item.badgeCount,
    );

    return Semantics(
      selected: selected,
      button: true,
      label: item.label,
      child: InkWell(
        onTap: () => _handleTabSelected(index),
        borderRadius: BorderRadius.circular(widget.isFloating ? 28 : 16),
        splashColor: Colors.transparent,
        highlightColor: Colors.transparent,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 24,
                height: 24,
                child: Center(child: animatedIcon),
              ),
              if (widget.showLabels) ...[
                const SizedBox(height: 2),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: color,
                    height: 1.1,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildGlassTabIcon(int index, {required bool selected}) {
    final item = widget.items[index];
    return Builder(
      builder: (context) {
        final iconColor =
            IconTheme.of(context).color ?? Theme.of(context).colorScheme.onSurface;
        final iconData = selected ? item.activeIcon : item.icon;
        Widget iconWidget;
        if (item.svgAsset != null) {
          iconWidget = SvgPicture.asset(
            item.svgAsset!,
            width: 20,
            height: 20,
            colorFilter: ColorFilter.mode(iconColor, BlendMode.srcIn),
          );
        } else {
          iconWidget = Badge(
            isLabelVisible: item.badgeCount > 0,
            label: Text(
              item.badgeCount > 99 ? '+99' : '+${item.badgeCount}',
              style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold),
            ),
            child: Icon(iconData, size: 22),
          );
        }
        return _wrapWithAnim(
          index,
          iconWidget,
          iconColor,
          iconData,
          item.badgeCount,
        );
      },
    );
  }

  Widget _buildBlurGlassNavbar(ColorScheme colorScheme) {
    final tabs = List.generate(widget.items.length, (index) {
      final item = widget.items[index];
      return GlassTab(
        icon: _buildGlassTabIcon(index, selected: false),
        activeIcon: _buildGlassTabIcon(index, selected: true),
        label: widget.showLabels ? item.label : null,
        semanticLabel: item.label,
      );
    });
    final selectedColor = colorScheme.onSecondaryContainer;
    final unselectedColor = colorScheme.onSurface.withValues(alpha: 0.65);
    final indicatorColor = colorScheme.secondaryContainer;
    const selectedLabelStyle = TextStyle(fontWeight: FontWeight.w700);
    const unselectedLabelStyle = TextStyle(fontWeight: FontWeight.w500);

    final bar = GlassTabBar.bottom(
      tabs: tabs,
      selectedIndex: widget.currentIndex,
      onTabSelected: _handleTabSelected,
      indicatorColor: indicatorColor,
      selectedIconColor: selectedColor,
      unselectedIconColor: unselectedColor,
      selectedLabelColor: selectedColor,
      unselectedLabelColor: unselectedColor,
      selectedLabelStyle: selectedLabelStyle,
      unselectedLabelStyle: unselectedLabelStyle,
      horizontalPadding: 0,
      verticalPadding: 0,
      barHeight: widget.isFloating ? 64 : 72,
      barBorderRadius: widget.isFloating ? 32 : 0,
      iconLabelSpacing: 2,
      labelFontSize: 10.5,
      iconSize: 22,
    );

    if (widget.isFloating) {
      return Padding(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
        child: bar,
      );
    }
    return bar;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Consumer(
      builder: (context, ref, _) {
        final useBlur = ref.watch(navbarGlassBlurProvider);
        if (useBlur) {
          return SlideTransition(
            position: _slideAnimation,
            child: SafeArea(
              top: false,
              child: _buildBlurGlassNavbar(colorScheme),
            ),
          );
        }

        final selectedColor = colorScheme.onSecondaryContainer;
        final unselectedColor = colorScheme.onSurface.withValues(alpha: 0.65);
        final indicatorColor = colorScheme.secondaryContainer.withValues(
          alpha: isDark ? 0.85 : 0.90,
        );

        final count = widget.items.length;
        final barHeight = widget.isFloating ? 64.0 : 72.0;
        final borderRadius =
            BorderRadius.circular(widget.isFloating ? 32.0 : 0.0);

        // Transparan glass tanpa BackdropFilter/shader agar scroll di bawah
        // navbar tetap ringan dan 60/120fps.
        final glassTop = isDark
            ? colorScheme.surfaceContainerHigh.withValues(alpha: 0.78)
            : Colors.white.withValues(alpha: 0.82);
        final glassBottom = isDark
            ? colorScheme.surfaceContainer.withValues(alpha: 0.72)
            : colorScheme.surfaceContainerHigh.withValues(alpha: 0.76);
        final borderColor = isDark
            ? Colors.white.withValues(alpha: 0.14)
            : Colors.black.withValues(alpha: 0.08);

        final barContent = Container(
          height: barHeight,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [glassTop, glassBottom],
            ),
            borderRadius: borderRadius,
            border: widget.isFloating
                ? Border.all(color: borderColor, width: 0.8)
                : Border(top: BorderSide(color: borderColor, width: 0.6)),
            boxShadow: widget.isFloating
                ? [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.28 : 0.10),
                      blurRadius: 16,
                      offset: const Offset(0, 6),
                    ),
                  ]
                : null,
          ),
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth =
                    count > 0 ? constraints.maxWidth / count : 0.0;
                final activeIndex =
                    count > 0 ? widget.currentIndex.clamp(0, count - 1) : 0;
                final pillWidth = widget.isFloating
                    ? itemWidth
                    : (itemWidth - 28).clamp(48.0, 74.0);
                final pillLeft =
                    activeIndex * itemWidth + (itemWidth - pillWidth) / 2;
                final pillVInset = widget.isFloating ? 0.0 : 8.0;
                final pillRadius = widget.isFloating ? 28.0 : 18.0;
                return Stack(
                  children: [
                    if (count > 0)
                      AnimatedPositioned(
                        duration: const Duration(milliseconds: 260),
                        curve: Curves.easeOutCubic,
                        left: pillLeft,
                        top: pillVInset,
                        bottom: pillVInset,
                        width: pillWidth,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: indicatorColor,
                            borderRadius: BorderRadius.circular(pillRadius),
                          ),
                        ),
                      ),
                    Row(
                      children: List.generate(count, (index) {
                        return Expanded(
                          child: _buildTabItem(
                            index,
                            selected: index == widget.currentIndex,
                            selectedColor: selectedColor,
                            unselectedColor: unselectedColor,
                          ),
                        );
                      }),
                    ),
                  ],
                );
              },
            ),
          ),
        );

        final Widget bar = widget.isFloating
            ? Padding(
                padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
                child: barContent,
              )
            : barContent;

        return SlideTransition(
          position: _slideAnimation,
          child: SafeArea(
            top: false,
            child: RepaintBoundary(child: bar),
          ),
        );
      },
    );
  }
}

class _SignalBuildPainter extends CustomPainter {
  final double progress;
  final Color color;

  const _SignalBuildPainter({required this.progress, required this.color});

  double _s(double v, double size) => v / 24.0 * size;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final cx = _s(4.0, w);
    final cy = _s(20.0, h);

    final dotPaint = Paint()..style = PaintingStyle.fill;
    final arcPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    final dotAlpha = _phase(progress, 0.00, 0.33);
    if (dotAlpha > 0) {
      dotPaint.color = color.withValues(alpha: dotAlpha);
      canvas.drawCircle(
        Offset(_s(6.18, w), _s(17.82, h)),
        _s(2.18, w),
        dotPaint,
      );
    }

    final sw1 = _s(2.83, w);
    final arc1Alpha = _phase(progress, 0.33, 0.66);
    if (arc1Alpha > 0) {
      arcPaint
        ..color = color.withValues(alpha: arc1Alpha)
        ..strokeWidth = sw1;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: _s(9.9, w)),
        -math.pi / 2,
        math.pi / 2,
        false,
        arcPaint,
      );
    }

    final sw2 = _s(2.83, w);
    final arc2Alpha = _phase(progress, 0.66, 1.00);
    if (arc2Alpha > 0) {
      arcPaint
        ..color = color.withValues(alpha: arc2Alpha)
        ..strokeWidth = sw2;
      canvas.drawArc(
        Rect.fromCircle(center: Offset(cx, cy), radius: _s(15.56, w)),
        -math.pi / 2,
        math.pi / 2,
        false,
        arcPaint,
      );
    }
  }

  double _phase(double p, double start, double end) {
    if (p <= start) return 0.0;
    if (p >= end) return 1.0;
    return (p - start) / (end - start);
  }

  @override
  bool shouldRepaint(_SignalBuildPainter old) =>
      old.progress != progress || old.color != color;
}
