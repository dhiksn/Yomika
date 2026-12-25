import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

/// Pembungkus layar non-reader: Scaffold luar menjaga Material ancestor,
/// ScaffoldMessenger/SnackBar, dan FAB; GlassScaffold di dalam menangani
/// app bar/bottom bar kaca beserta z-order-nya.
class GlassPageScaffold extends StatelessWidget {
  final Widget body;
  final Widget? appBar;
  final Widget? bottomBar;
  final Widget? floatingActionButton;
  final Color? backgroundColor;
  final bool resizeToAvoidBottomInset;
  final bool extendBody;
  final bool edgeFade;
  final GlassStatusBarStyle statusBarStyle;

  const GlassPageScaffold({
    super.key,
    required this.body,
    this.appBar,
    this.bottomBar,
    this.floatingActionButton,
    this.backgroundColor,
    this.resizeToAvoidBottomInset = true,
    this.extendBody = false,
    this.edgeFade = false,
    this.statusBarStyle = GlassStatusBarStyle.none,
  });

  @override
  Widget build(BuildContext context) {
    final bg = backgroundColor ?? Theme.of(context).scaffoldBackgroundColor;
    return Scaffold(
      backgroundColor: bg,
      // Resize keyboard ditangani GlassScaffold di dalam agar tidak dobel.
      resizeToAvoidBottomInset: false,
      floatingActionButton: floatingActionButton,
      body: GlassScaffold(
        backgroundColor: bg,
        appBar: appBar,
        bottomBar: bottomBar,
        extendBody: extendBody,
        edgeFade: edgeFade,
        statusBarStyle: statusBarStyle,
        resizeToAvoidBottomInset: resizeToAvoidBottomInset,
        body: body,
      ),
    );
  }
}
