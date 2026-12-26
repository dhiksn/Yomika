import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_overlay_style.dart';

const Duration kGlassModalOpenDuration = Duration(milliseconds: 220);
const Duration kGlassModalCloseDuration = Duration(milliseconds: 200);
const double kSolidSheetMaxHeightFraction = 0.7;
const double kGlassCompactDialogMaxWidth = 300;
const double kGlassCompactDialogRadius = 20;
const double kGlassCompactDialogPadding = 16;
const double kGlassCompactTouchTarget = 48;

/// Modal memakai jalur minimal (tanpa shader) dan tanpa blur agar animasi
/// buka/tutup tetap halus di perangkat kelas menengah.
LiquidGlassSettings _glassModalSettings(BuildContext context) {
  return glassOverlaySettings(context).copyWith(blur: 0, frost: 0);
}

/// Bottom sheet SOLID dari colorScheme, tanpa kaca dan tanpa blur.
/// Sudut atas membulat, drag handle opsional, tinggi maksimal 70% layar.
Future<T?> showSolidBottomSheet<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool isDismissible = true,
  bool enableDrag = true,
  bool showDragHandle = true,
  bool predictiveBack = false,
  double maxHeightFraction = kSolidSheetMaxHeightFraction,
  double topRadius = 24,
}) {
  final scheme = Theme.of(context).colorScheme;
  if (predictiveBack) {
    // Biarkan builder menggambar surface solid + PredictiveBackBottomSheet
    // sendiri di atas route transparan agar saat gesture back menyusut,
    // seluruh panel ikut menyusut dan tidak ada latar solid yang tertinggal
    // menempel di tepi bawah.
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      isDismissible: isDismissible,
      enableDrag: enableDrag,
      backgroundColor: Colors.transparent,
      elevation: 0,
      builder: builder,
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    isDismissible: isDismissible,
    enableDrag: enableDrag,
    backgroundColor: scheme.surfaceContainerHigh,
    elevation: 0,
    clipBehavior: Clip.antiAlias,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(topRadius)),
    ),
    builder: (sheetContext) {
      final mq = MediaQuery.of(sheetContext);
      final sheetScheme = Theme.of(sheetContext).colorScheme;
      return Material(
        color: sheetScheme.surfaceContainerHigh,
        child: SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: mq.size.height * maxHeightFraction,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (showDragHandle)
                  Padding(
                    padding: const EdgeInsets.only(top: 10, bottom: 6),
                    child: Container(
                      width: 36,
                      height: 4,
                      decoration: BoxDecoration(
                        color: sheetScheme.onSurfaceVariant.withValues(alpha: 0.35),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                Flexible(child: builder(sheetContext)),
              ],
            ),
          ),
        ),
      );
    },
  );
}

class GlassCompactDialogAction {
  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;
  final bool isDestructive;
  final Color? tintColor;
  final Color? foregroundColor;

  const GlassCompactDialogAction({
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
    this.isDestructive = false,
    this.tintColor,
    this.foregroundColor,
  });
}

/// Frame dialog kaca ringkas: padding 16, radius 20, tombol minimal 48 dp.
class GlassCompactDialogFrame extends StatelessWidget {
  final String? title;
  final Widget content;
  final List<GlassCompactDialogAction> actions;
  final double maxWidth;

  const GlassCompactDialogFrame({
    super.key,
    this.title,
    required this.content,
    required this.actions,
    this.maxWidth = kGlassCompactDialogMaxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scrollChild = title == null
        ? content
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title!,
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.bold,
                  color: scheme.onSurface,
                ),
              ),
              const SizedBox(height: 8),
              content,
            ],
          );
    return ConstrainedBox(
      constraints: BoxConstraints(maxWidth: maxWidth),
      child: GlassContainer.card(
        settings: _glassModalSettings(context),
        quality: GlassQuality.minimal,
        shape: const LiquidRoundedSuperellipse(
          borderRadius: kGlassCompactDialogRadius,
        ),
        padding: EdgeInsets.zero,
        child: Material(
          type: MaterialType.transparency,
          child: DefaultTextStyle(
            style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
              color: scheme.onSurface,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(
                      kGlassCompactDialogPadding,
                      kGlassCompactDialogPadding,
                      kGlassCompactDialogPadding,
                      8,
                    ),
                    child: scrollChild,
                  ),
                ),
                if (actions.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
                    child: _CompactDialogActions(actions: actions),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CompactDialogActions extends StatelessWidget {
  final List<GlassCompactDialogAction> actions;

  const _CompactDialogActions({required this.actions});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 8,
      runSpacing: 4,
      children: [
        for (final action in actions)
          _buildButton(context, scheme, action),
      ],
    );
  }

  Widget _buildButton(
    BuildContext context,
    ColorScheme scheme,
    GlassCompactDialogAction action,
  ) {
    final isFilled = action.isPrimary || action.tintColor != null;
    final fill = action.tintColor ??
        (action.isPrimary ? scheme.primary : null);
    final foreground = action.foregroundColor ??
        (action.isDestructive
            ? scheme.error
            : (isFilled ? scheme.onPrimary : scheme.primary));
    const shape = StadiumBorder();
    const minimumSize = Size(0, kGlassCompactTouchTarget);
    const padding = EdgeInsets.symmetric(horizontal: 14);
    const textStyle = TextStyle(fontSize: 14, fontWeight: FontWeight.w600);

    if (isFilled) {
      return FilledButton(
        onPressed: action.onPressed,
        style: FilledButton.styleFrom(
          backgroundColor: fill,
          foregroundColor: foreground,
          minimumSize: minimumSize,
          padding: padding,
          tapTargetSize: MaterialTapTargetSize.padded,
          shape: shape,
          textStyle: textStyle,
        ),
        child: Text(action.label),
      );
    }

    return TextButton(
      onPressed: action.onPressed,
      style: TextButton.styleFrom(
        foregroundColor: foreground,
        minimumSize: minimumSize,
        padding: padding,
        tapTargetSize: MaterialTapTargetSize.padded,
        shape: shape,
        textStyle: textStyle,
      ),
      child: Text(action.label),
    );
  }
}

/// Dialog kaca ringkas dengan transisi fade + scale 220/200 ms.
Future<T?> showGlassCompactDialog<T>({
  required BuildContext context,
  required Widget content,
  required List<GlassCompactDialogAction> actions,
  String? title,
  bool barrierDismissible = false,
  double maxWidth = kGlassCompactDialogMaxWidth,
}) {
  return showGlassCompactDialogFrame<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    builder: (dialogContext) => GlassCompactDialogFrame(
      title: title,
      maxWidth: maxWidth,
      actions: actions,
      content: content,
    ),
  );
}

/// Varian builder untuk dialog yang stateful (validasi/loading) namun tetap
/// memakai frame, transisi, barrier, dan keyboard handling yang sama.
Future<T?> showGlassCompactDialogFrame<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = false,
}) {
  final barrierLabel =
      MaterialLocalizations.of(context).modalBarrierDismissLabel;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: glassOverlayBarrierColor(context),
    transitionDuration: kGlassModalOpenDuration,
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      return AnimatedPadding(
        padding: MediaQuery.viewInsetsOf(dialogContext),
        duration: const Duration(milliseconds: 100),
        curve: Curves.decelerate,
        child: MediaQuery.removeViewInsets(
          context: dialogContext,
          removeLeft: true,
          removeTop: true,
          removeRight: true,
          removeBottom: true,
          child: SafeArea(
            child: Center(child: builder(dialogContext)),
          ),
        ),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.96, end: 1.0).animate(curved),
          child: child,
        ),
      );
    },
  );
}
