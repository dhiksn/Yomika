import 'package:material_ui/material_ui.dart';

import '../../core/storage/glass_effects_preferences.dart';
import 'glass_overlay_style.dart';

const Duration kGlassModalOpenDuration = Duration(milliseconds: 240);
const Duration kGlassModalCloseDuration = Duration(milliseconds: 190);
const double kSolidSheetMaxHeightFraction = 0.7;
const double kGlassCompactDialogMaxWidth = 310;
const double kGlassCompactDialogRadius = 28;
const double kGlassCompactDialogPadding = 20;
const double kGlassCompactTouchTarget = 48;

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

/// Frame dialog kaca bergaya iOS 26: sudut superellipse membulat besar,
/// frosted backdrop blur adaptif (menghormati mode "Kurangi efek kaca"),
/// border spekular tipis, dan tombol kapsul (pill) penuh.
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
    final isDark = theme.brightness == Brightness.dark;
    final reduced = GlassEffectsPreferences.isReduced();

    final borderColor = isDark
        ? Colors.white.withValues(alpha: 0.14)
        : Colors.black.withValues(alpha: 0.08);
    final titleColor = isDark
        ? const Color(0xFFF5F5F7)
        : const Color(0xFF000000);

    final scrollChild = title == null
        ? content
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title!,
                style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.35,
                  color: titleColor,
                ),
              ),
              const SizedBox(height: 8),
              content,
            ],
          );

    final innerContent = Material(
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
                padding: EdgeInsets.fromLTRB(
                  kGlassCompactDialogPadding,
                  kGlassCompactDialogPadding,
                  kGlassCompactDialogPadding,
                  actions.isEmpty ? kGlassCompactDialogPadding : 12,
                ),
                child: scrollChild,
              ),
            ),
            if (actions.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: _CompactDialogActions(actions: actions),
              ),
          ],
        ),
      ),
    );

    final radius = BorderRadius.circular(kGlassCompactDialogRadius);

    final Widget surface;
    if (reduced) {
      // Mode "Kurangi efek kaca": pakai permukaan solid datar tanpa gradient,
      // transparansi, maupun BoxShadow blur besar agar animasi buka/tutup ringan.
      surface = Material(
        color: scheme.surfaceContainerHigh,
        borderRadius: radius,
        elevation: 6,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.35 : 0.14),
        clipBehavior: Clip.antiAlias,
        child: innerContent,
      );
    } else {
      final surfaceTop = isDark
          ? const Color(0xFF2A2A2E).withValues(alpha: 0.96)
          : const Color(0xFFFFFFFF).withValues(alpha: 0.98);
      final surfaceBottom = isDark
          ? const Color(0xFF1F1F23).withValues(alpha: 0.95)
          : const Color(0xFFF4F4F8).withValues(alpha: 0.95);
      final panel = Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [surfaceTop, surfaceBottom],
          ),
          borderRadius: radius,
          border: Border.all(color: borderColor, width: 0.9),
        ),
        child: innerContent,
      );
      surface = DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: isDark ? 0.38 : 0.14),
              blurRadius: 22,
              spreadRadius: -5,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: radius,
          child: panel,
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: surface,
      ),
    );
  }
}

class _CompactDialogActions extends StatelessWidget {
  final List<GlassCompactDialogAction> actions;

  const _CompactDialogActions({required this.actions});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    if (actions.length == 1) {
      return _buildPillButton(context, scheme, isDark, actions.first);
    }

    if (actions.length == 2) {
      return Row(
        children: [
          Expanded(
            child: _buildPillButton(context, scheme, isDark, actions[0]),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _buildPillButton(context, scheme, isDark, actions[1]),
          ),
        ],
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < actions.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          _buildPillButton(context, scheme, isDark, actions[i]),
        ],
      ],
    );
  }

  Widget _buildPillButton(
    BuildContext context,
    ColorScheme scheme,
    bool isDark,
    GlassCompactDialogAction action,
  ) {
    final isFilled = action.isPrimary || action.tintColor != null;
    final isDestructiveTint = action.isDestructive && !isFilled;

    final Color bgColor;
    final Color fgColor;

    if (isFilled) {
      bgColor = action.tintColor ?? scheme.primary;
      fgColor = action.foregroundColor ??
          (action.tintColor != null ? Colors.white : scheme.onPrimary);
    } else if (isDestructiveTint) {
      bgColor = scheme.error.withValues(alpha: isDark ? 0.22 : 0.12);
      fgColor = action.foregroundColor ?? scheme.error;
    } else {
      bgColor = isDark
          ? Colors.white.withValues(alpha: 0.12)
          : Colors.black.withValues(alpha: 0.06);
      fgColor = action.foregroundColor ??
          (isDark ? const Color(0xFFF5F5F7) : const Color(0xFF1C1C1E));
    }

    final enabled = action.onPressed != null;

    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Material(
        color: bgColor,
        shape: const StadiumBorder(),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: action.onPressed,
          customBorder: const StadiumBorder(),
          child: ConstrainedBox(
            constraints: const BoxConstraints(
              minHeight: kGlassCompactTouchTarget,
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Center(
                child: Text(
                  action.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    letterSpacing: -0.2,
                    color: fgColor,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Dialog kaca ringkas dengan transisi iOS (fade + subtle zoom-in 1.08 → 1.0).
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
  final reduced = GlassEffectsPreferences.isReduced();
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: glassOverlayBarrierColor(context),
    transitionDuration:
        reduced ? const Duration(milliseconds: 160) : kGlassModalOpenDuration,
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
      final boundary = RepaintBoundary(child: child);
      if (reduced) {
        return FadeTransition(
          opacity: CurvedAnimation(
            parent: animation,
            curve: Curves.easeOut,
            reverseCurve: Curves.easeIn,
          ),
          child: boundary,
        );
      }
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.94, end: 1.0).animate(curved),
          child: boundary,
        ),
      );
    },
  );
}
