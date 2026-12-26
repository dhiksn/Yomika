import 'dart:math' as math;
import 'package:flutter_svg/flutter_svg.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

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

  Widget _buildTabIcon(int index, {required bool selected}) {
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

  List<GlassTab> _buildTabs() {
    return List.generate(widget.items.length, (index) {
      final item = widget.items[index];
      return GlassTab(
        icon: _buildTabIcon(index, selected: false),
        activeIcon: _buildTabIcon(index, selected: true),
        label: widget.showLabels ? item.label : null,
        semanticLabel: item.label,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final tabs = _buildTabs();
    final colorScheme = Theme.of(context).colorScheme;
    // Samakan dengan warna navbar lama: pill secondaryContainer, ikon/label
    // terpilih onSecondaryContainer, nonaktif onSurface 65%.
    final selectedColor = colorScheme.onSecondaryContainer;
    final unselectedColor = colorScheme.onSurface.withValues(alpha: 0.65);
    final indicatorColor = colorScheme.secondaryContainer;
    final selectedLabelStyle = const TextStyle(fontWeight: FontWeight.w700);
    final unselectedLabelStyle = const TextStyle(fontWeight: FontWeight.w500);

    final Widget bar;
    if (widget.isFloating) {
      bar = Padding(
        padding: const EdgeInsets.only(left: 16, right: 16, bottom: 12),
        child: GlassTabBar.bottom(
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
          barHeight: 64,
          barBorderRadius: 32,
          iconLabelSpacing: 2,
          labelFontSize: 10.5,
          iconSize: 22,
        ),
      );
    } else {
      bar = GlassTabBar.bottom(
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
        barHeight: 72,
        barBorderRadius: 0,
        iconLabelSpacing: 2,
        labelFontSize: 10.5,
        iconSize: 22,
      );
    }

    return SlideTransition(
      position: _slideAnimation,
      child: SafeArea(
        top: false,
        child: bar,
      ),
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
