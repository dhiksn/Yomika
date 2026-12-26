import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import 'glass_overlay_style.dart';

/// Satu aksi untuk menu bergaya iOS.
class GlassMoreMenuItem<T> {
  final T value;
  final String label;
  final IconData icon;
  final bool isDestructive;
  final bool isSelected;

  const GlassMoreMenuItem({
    required this.value,
    required this.label,
    required this.icon,
    this.isDestructive = false,
    this.isSelected = false,
  });
}

/// Menu dropdown bergaya iOS dengan trigger kustom.
///
/// Warna panel, ikon, teks, dan indikator pilihan diambil dari colorScheme.
class GlassMenuDropdown<T> extends StatelessWidget {
  final List<GlassMoreMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final Widget Function(BuildContext context, VoidCallback toggleMenu)
      triggerBuilder;
  final double menuWidth;
  final String? menuSemanticLabel;

  const GlassMenuDropdown({
    super.key,
    required this.items,
    required this.onSelected,
    required this.triggerBuilder,
    this.menuWidth = 230,
    this.menuSemanticLabel = 'Menu',
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;

    return GlassMenu(
      triggerBuilder: triggerBuilder,
      menuSemanticLabel: menuSemanticLabel,
      items: [
        for (final item in items)
          GlassMenuItem(
            title: item.label,
            icon: Icon(item.icon),
            iconSize: 18,
            iconColor: item.isDestructive
                ? scheme.error
                : (item.isSelected
                    ? scheme.primary
                    : scheme.onSurfaceVariant),
            titleStyle: TextStyle(
              fontSize: 14,
              fontWeight: item.isSelected ? FontWeight.w600 : FontWeight.w500,
              color: item.isDestructive
                  ? scheme.error
                  : (item.isSelected ? scheme.primary : scheme.onSurface),
            ),
            trailing: item.isSelected
                ? Icon(Icons.check_rounded, size: 18, color: scheme.primary)
                : null,
            isSelected: item.isSelected,
            semanticsSelected: item.isSelected,
            isDestructive: item.isDestructive,
            onTap: () => onSelected(item.value),
          ),
      ],
      settings: glassOverlaySettings(context).copyWith(blur: 0, frost: 0),
      quality: GlassQuality.minimal,
      morphSpeed: MorphSpeed.fast,
      enableInteractionGlow: false,
      // Izinkan press lalu geser jari vertikal ke item menu (slide-to-select)
      // tanpa harus mengangkat jari dulu.
      enableContinuousSwipe: true,
      autoAdjustToScreen: true,
      menuWidth: menuWidth,
      menuPadding: const EdgeInsets.all(12),
      selectionColor: scheme.secondaryContainer.withValues(alpha: 0.55),
      useRootOverlay: true,
    );
  }
}

/// Menu titik-tiga memakai GlassMenu bergaya iOS dengan trigger IconButton
/// yang mempertahankan ukuran, posisi, tooltip, dan callback semula.
class GlassMoreMenu<T> extends StatelessWidget {
  final List<GlassMoreMenuItem<T>> items;
  final ValueChanged<T> onSelected;
  final String? tooltip;
  final Color? iconColor;
  final double iconSize;
  final double menuWidth;

  const GlassMoreMenu({
    super.key,
    required this.items,
    required this.onSelected,
    this.tooltip,
    this.iconColor,
    this.iconSize = 24,
    this.menuWidth = 230,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final resolvedTooltip =
        tooltip ?? MaterialLocalizations.of(context).showMenuTooltip;

    return GlassMenuDropdown<T>(
      menuWidth: menuWidth,
      menuSemanticLabel: 'Menu',
      items: items,
      onSelected: onSelected,
      triggerBuilder: (context, toggleMenu) => IconButton(
        icon: Icon(
          Icons.more_vert_rounded,
          size: iconSize,
          color: iconColor ?? scheme.onSurface,
        ),
        tooltip: resolvedTooltip,
        onPressed: toggleMenu,
      ),
    );
  }
}
