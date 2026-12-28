import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/storage/local_storage.dart';
import '../../core/providers/app_providers.dart';
import '../../shared/models/content_mode.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'manage_content_modes_screen.dart';

/// Menampilkan dialog ringkas di tengah untuk pemilihan Mode Konten.
Future<void> showContentModeDialog(
  BuildContext context, [
  WidgetRef? ref,
]) async {
  await showGlassCompactDialog<void>(
    context: context,
    barrierDismissible: true,
    maxWidth: 340,
    content: _ContentModeDialogBody(parentRef: ref),
    actions: [
      GlassCompactDialogAction(
        label: 'Kelola',
        onPressed: () async {
          Navigator.of(context).pop();
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => const ManageContentModesScreen(),
            ),
          );
        },
      ),
      GlassCompactDialogAction(
        label: 'Tutup',
        isPrimary: true,
        onPressed: () => Navigator.of(context).pop(),
      ),
    ],
  );
}

class _ContentModeDialogBody extends ConsumerStatefulWidget {
  final WidgetRef? parentRef;

  const _ContentModeDialogBody({this.parentRef});

  @override
  ConsumerState<_ContentModeDialogBody> createState() =>
      _ContentModeDialogBodyState();
}

class _ContentModeDialogBodyState
    extends ConsumerState<_ContentModeDialogBody> {
  late String _activeModeId;
  late List<ContentMode> _modes;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  void _refresh() {
    setState(() {
      _activeModeId = LocalStorage.getActiveContentModeId();
      _modes = LocalStorage.getContentModes();
    });
  }

  void _selectMode(ContentMode mode) {
    if (_activeModeId == mode.id) {
      Navigator.pop(context);
      return;
    }

    if (widget.parentRef != null) {
      widget.parentRef!
          .read(activeContentModeProvider.notifier)
          .setMode(mode.id);
    } else {
      ref.read(activeContentModeProvider.notifier).setMode(mode.id);
    }

    Navigator.pop(context);

    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Row(
          children: [
            const Icon(
              Icons.check_circle_rounded,
              color: Colors.white,
              size: 20,
            ),
            const SizedBox(width: 10),
            Text('Beralih ke mode ${mode.name}'),
          ],
        ),
        behavior: SnackBarBehavior.floating,
        margin: const EdgeInsets.only(left: 16, right: 16, bottom: 16),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  IconData _getModeIcon(String id) {
    switch (id) {
      case ContentMode.defaultNormalId:
        return Icons.auto_stories_rounded;
      case ContentMode.defaultRestrictedId:
        return Icons.lock_rounded;
      default:
        return Icons.style_rounded;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Clean centered header
        Text(
          'Mode Konten',
          style: theme.textTheme.titleMedium?.copyWith(
            fontWeight: FontWeight.w700,
            fontSize: 18,
            letterSpacing: -0.35,
            color: isDark ? const Color(0xFFF5F5F7) : const Color(0xFF000000),
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Pilih library konten yang ingin ditampilkan',
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 12.5,
            color: scheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 16),

        // Mode options
        for (var i = 0; i < _modes.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _buildModeCard(_modes[i], scheme, isDark),
        ],
      ],
    );
  }

  Widget _buildModeCard(
    ContentMode mode,
    ColorScheme scheme,
    bool isDark,
  ) {
    final isSelected = mode.id == _activeModeId;
    final favCount = LocalStorage.getFavorites(modeId: mode.id).length;
    final histCount = LocalStorage.getHistory(modeId: mode.id).length;

    final cardBg = isSelected
        ? scheme.primary.withValues(alpha: isDark ? 0.14 : 0.08)
        : (isDark
            ? Colors.white.withValues(alpha: 0.04)
            : Colors.black.withValues(alpha: 0.03));
    final borderColor = isSelected
        ? scheme.primary.withValues(alpha: isDark ? 0.65 : 0.55)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));
    final iconBg = isSelected
        ? scheme.primary.withValues(alpha: isDark ? 0.22 : 0.14)
        : (isDark
            ? Colors.white.withValues(alpha: 0.08)
            : Colors.black.withValues(alpha: 0.06));
    final iconColor = isSelected ? scheme.primary : scheme.onSurfaceVariant;

    return Material(
      color: cardBg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: borderColor, width: isSelected ? 1.2 : 0.8),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _selectMode(mode),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  _getModeIcon(mode.id),
                  size: 20,
                  color: iconColor,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            mode.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.2,
                              color: isSelected
                                  ? scheme.primary
                                  : scheme.onSurface,
                            ),
                          ),
                        ),
                        if (mode.isDefault) ...[
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: isDark
                                  ? Colors.white.withValues(alpha: 0.10)
                                  : Colors.black.withValues(alpha: 0.06),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Bawaan',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '$favCount favorit · $histCount riwayat',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              if (isSelected)
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: scheme.primary,
                  ),
                  child: Icon(
                    Icons.check_rounded,
                    size: 14,
                    color: scheme.onPrimary,
                  ),
                )
              else
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.35),
                      width: 1.5,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
