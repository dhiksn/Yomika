import 'package:material_ui/material_ui.dart';

/// Broadcasts whether a subtree (such as a tab inside [IndexedStack] or an
/// obscured route) is currently visible to the user.
///
/// Paired with [VisibleListenableBuilder], this lets offscreen tabs defer
/// expensive storage scans and widget rebuilds until the user actually switches
/// back to them.
class TabVisibilityScope extends InheritedWidget {
  final bool isVisible;

  const TabVisibilityScope({
    super.key,
    required this.isVisible,
    required super.child,
  });

  /// Returns `true` when no [TabVisibilityScope] ancestor is present (e.g.
  /// standalone screens or isolated widget tests).
  static bool isVisibleOf(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<TabVisibilityScope>();
    return scope?.isVisible ?? true;
  }

  @override
  bool updateShouldNotify(TabVisibilityScope oldWidget) =>
      isVisible != oldWidget.isVisible;
}

/// Drop-in replacement for [ListenableBuilder] that defers rebuilds while
/// inside an offscreen/obscured [TabVisibilityScope] and flushes once when
/// visibility returns.
class VisibleListenableBuilder extends StatefulWidget {
  final Listenable listenable;
  final TransitionBuilder builder;
  final Widget? child;

  const VisibleListenableBuilder({
    super.key,
    required this.listenable,
    required this.builder,
    this.child,
  });

  @override
  State<VisibleListenableBuilder> createState() =>
      _VisibleListenableBuilderState();
}

class _VisibleListenableBuilderState extends State<VisibleListenableBuilder> {
  bool _isVisible = true;
  bool _hasPendingUpdate = false;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_handleListenableChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TabVisibilityScope.isVisibleOf(context);
    final becameVisible = !_isVisible && visible;
    _isVisible = visible;
    if (becameVisible && _hasPendingUpdate) {
      _hasPendingUpdate = false;
    }
  }

  @override
  void didUpdateWidget(covariant VisibleListenableBuilder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.listenable != widget.listenable) {
      oldWidget.listenable.removeListener(_handleListenableChanged);
      widget.listenable.addListener(_handleListenableChanged);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_handleListenableChanged);
    super.dispose();
  }

  void _handleListenableChanged() {
    if (!mounted) return;
    if (!_isVisible) {
      _hasPendingUpdate = true;
      return;
    }
    _hasPendingUpdate = false;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return widget.builder(context, widget.child);
  }
}
