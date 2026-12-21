import 'package:material_ui/material_ui.dart';
import 'package:manga_page_view/manga_page_view.dart';

/// Animated floating toast displayed briefly when transitioning between chapters.
class ReaderChapterToast extends StatelessWidget {
  final String? text;
  final bool visible;

  const ReaderChapterToast({
    super.key,
    required this.text,
    required this.visible,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IgnorePointer(
      child: AnimatedOpacity(
        opacity: visible && text != null && text!.isNotEmpty ? 1.0 : 0.0,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
        child: AnimatedSlide(
          offset: visible ? Offset.zero : const Offset(0, 0.25),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          child: Center(
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 24),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xE615171C),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(
                  color: theme.colorScheme.primary.withValues(alpha: 0.45),
                  width: 1,
                ),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 16,
                    offset: Offset(0, 6),
                  ),
                ],
              ),
              child: Text(
                text ?? '',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact pill indicator used by [MangaPageView] edge drag gestures.
class ReaderEdgeDragPill extends StatelessWidget {
  final MangaPageViewEdgeGestureInfo info;
  final String readyLabel;
  final String idleLabel;
  final IconData icon;

  const ReaderEdgeDragPill({
    super.key,
    required this.info,
    required this.readyLabel,
    required this.idleLabel,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final progress = info.progress.clamp(0.0, 1.0);
    if (progress <= 0.02) return const SizedBox.shrink();

    final triggered = info.isTriggered;
    final isHorizontal = info.edge.isHorizontal;
    final fgColor = triggered
        ? theme.colorScheme.onPrimaryContainer
        : Colors.white;
    final labelText = Text(
      triggered ? readyLabel : idleLabel,
      textAlign: isHorizontal ? TextAlign.center : TextAlign.start,
      maxLines: isHorizontal ? 3 : 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(
        fontSize: isHorizontal ? 11 : 12.5,
        fontWeight: FontWeight.w600,
        color: fgColor,
      ),
    );

    return Center(
      child: Opacity(
        opacity: (progress * 1.5).clamp(0.0, 1.0),
        child: Container(
          margin: isHorizontal ? const EdgeInsets.symmetric(horizontal: 4) : null,
          padding: EdgeInsets.symmetric(
            horizontal: isHorizontal ? 8 : 14,
            vertical: isHorizontal ? 10 : 8,
          ),
          decoration: BoxDecoration(
            color: triggered
                ? theme.colorScheme.primaryContainer
                : const Color(0xDE16181D),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: triggered
                  ? theme.colorScheme.primary
                  : Colors.white.withValues(alpha: 0.16),
              width: 1,
            ),
            boxShadow: const [
              BoxShadow(
                color: Colors.black45,
                blurRadius: 10,
                offset: Offset(0, 4),
              ),
            ],
          ),
          child: isHorizontal
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: fgColor),
                    const SizedBox(height: 6),
                    labelText,
                  ],
                )
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 16, color: fgColor),
                    const SizedBox(width: 8),
                    Flexible(child: labelText),
                  ],
                ),
        ),
      ),
    );
  }
}
