import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageRoute, CupertinoSwitch;
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';

import '../../../shared/widgets/glass_page_scaffold.dart';

/// Palet warna adaptif untuk layar pengaturan bergaya iOS.
/// Mempertahankan `theme.scaffoldBackgroundColor` aplikasi agar mode Gelap,
/// AMOLED, dan Terang tetap konsisten.
class IosSettingsPalette {
  final Color backgroundColor;
  final Color cardColor;
  final Color headerColor;
  final Color titleColor;
  final Color subtitleColor;

  const IosSettingsPalette({
    required this.backgroundColor,
    required this.cardColor,
    required this.headerColor,
    required this.titleColor,
    required this.subtitleColor,
  });

  factory IosSettingsPalette.of(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    return IosSettingsPalette(
      backgroundColor: theme.scaffoldBackgroundColor,
      cardColor: isDark
          ? theme.colorScheme.surfaceContainerHigh
          : const Color(0xFFFFFFFF),
      headerColor: isDark
          ? const Color(0xFF98989D)
          : const Color(0xFF6D6D72),
      titleColor: isDark
          ? const Color(0xFFF2F2F7)
          : const Color(0xFF000000),
      subtitleColor: theme.colorScheme.onSurfaceVariant,
    );
  }
}

/// Scaffold standar layar pengaturan bergaya iOS dengan `GlassAppBar.pinned`
/// dan `GlassLargeTitle` yang mengecil otomatis saat di-scroll.
class IosSettingsScaffold extends StatefulWidget {
  final String title;
  final List<Widget> children;
  final Widget? loadingBody;

  const IosSettingsScaffold({
    super.key,
    required this.title,
    required this.children,
    this.loadingBody,
  });

  @override
  State<IosSettingsScaffold> createState() => _IosSettingsScaffoldState();
}

class _IosSettingsScaffoldState extends State<IosSettingsScaffold> {
  final GlassLargeTitleController _titleController =
      GlassLargeTitleController();

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final palette = IosSettingsPalette.of(context);
    const toolbarHeight = 48.0;
    final topInset = MediaQuery.paddingOf(context).top;

    return RepaintBoundary(
      child: GlassPageScaffold(
      backgroundColor: palette.backgroundColor,
      extendBody: true,
      appBar: GlassAppBar.pinned(
        centerTitle: true,
        toolbarHeight: toolbarHeight,
        buttonSize: 36.0,
        largeTitleController: _titleController,
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: true,
        backdropBlurSigma: 0.0,
        backdropTint: palette.backgroundColor.withValues(
          alpha: isDark ? 0.92 : 0.94,
        ),
        groupBackdrop: false,
        title: Text(
          widget.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: palette.titleColor,
            fontSize: 17,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.4,
          ),
        ),
      ),
      body: widget.loadingBody ??
          RepaintBoundary(
            child: CustomScrollView(
              controller: _titleController.scrollController,
              physics: const BouncingScrollPhysics(
                parent: AlwaysScrollableScrollPhysics(),
              ),
              slivers: [
                SliverToBoxAdapter(
                  child: SizedBox(height: topInset + toolbarHeight + 4),
                ),
                GlassLargeTitle(
                  text: widget.title,
                  controller: _titleController,
                  color: palette.titleColor,
                  padding: const EdgeInsetsDirectional.fromSTEB(20, 4, 20, 14),
                ),
                SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ...widget.children,
                      SizedBox(
                        height: MediaQuery.paddingOf(context).bottom + 32,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ),
    );
  }
}

/// Header section huruf kapital bergaya iOS di atas `IosSettingsGroup`.
class IosSettingsSectionHeader extends StatelessWidget {
  final String title;
  final Widget? trailing;
  final Color? color;

  const IosSettingsSectionHeader(
    this.title, {
    super.key,
    this.trailing,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final palette = IosSettingsPalette.of(context);
    final label = Text(
      title.toUpperCase(),
      style: TextStyle(
        color: color ?? palette.headerColor,
        fontSize: 12.5,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.4,
      ),
    );
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(32, 0, 20, 7),
      child: trailing == null
          ? label
          : Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: label),
                trailing!,
              ],
            ),
    );
  }
}

/// Kartu inset-grouped bergaya iOS yang membungkus baris pengaturan.
class IosSettingsGroup extends StatelessWidget {
  final List<Widget> children;
  final double dividerIndent;

  const IosSettingsGroup({
    super.key,
    required this.children,
    this.dividerIndent = 60,
  });

  @override
  Widget build(BuildContext context) {
    final palette = IosSettingsPalette.of(context);
    return GlassGroupedSection(
      surfaceStyle: GlassSurfaceStyle.solid,
      color: palette.cardColor,
      dividerIndent: dividerIndent,
      margin: const EdgeInsets.symmetric(horizontal: 16),
      children: children,
    );
  }
}

/// Badge ikon kotak membulat `30×30` berwarna khas iOS Settings.
class IosSettingsIconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;

  const IosSettingsIconBadge({
    super.key,
    required this.icon,
    required this.color,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 30,
      height: 30,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Icon(
        icon,
        color: Colors.white,
        size: 18,
      ),
    );
  }
}

/// Baris menu navigasi/aksi di dalam `IosSettingsGroup`.
class IosSettingsTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool enabled;
  final Color? titleColor;

  const IosSettingsTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.enabled = true,
    this.titleColor,
  });

  @override
  Widget build(BuildContext context) {
    final palette = IosSettingsPalette.of(context);
    final effectiveTitleColor = enabled
        ? (titleColor ?? palette.titleColor)
        : palette.titleColor.withValues(alpha: 0.4);
    final effectiveSubtitleColor = enabled
        ? palette.subtitleColor
        : palette.subtitleColor.withValues(alpha: 0.4);

    final tile = GlassListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
      leading: leading,
      title: Text(title),
      titleStyle: TextStyle(
        color: effectiveTitleColor,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      subtitleStyle: TextStyle(
        color: effectiveSubtitleColor,
        fontSize: 12.5,
        height: 1.25,
      ),
      trailing: trailing ?? GlassListTile.chevron,
      onTap: enabled ? onTap : null,
    );

    if (!enabled) {
      return Opacity(opacity: 0.65, child: tile);
    }
    return tile;
  }
}

/// Baris toggle bergaya iOS dengan `CupertinoSwitch`.
class IosSettingsSwitchTile extends StatelessWidget {
  final Widget? leading;
  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool>? onChanged;

  const IosSettingsSwitchTile({
    super.key,
    this.leading,
    required this.title,
    this.subtitle,
    required this.value,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onChanged != null;
    final palette = IosSettingsPalette.of(context);
    final effectiveTitleColor = enabled
        ? palette.titleColor
        : palette.titleColor.withValues(alpha: 0.4);
    final effectiveSubtitleColor = enabled
        ? palette.subtitleColor
        : palette.subtitleColor.withValues(alpha: 0.4);

    final tile = GlassListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      leading: leading,
      title: Text(title),
      titleStyle: TextStyle(
        color: effectiveTitleColor,
        fontSize: 15.5,
        fontWeight: FontWeight.w500,
        letterSpacing: -0.2,
      ),
      subtitle: subtitle != null
          ? Text(
              subtitle!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            )
          : null,
      subtitleStyle: TextStyle(
        color: effectiveSubtitleColor,
        fontSize: 12.5,
        height: 1.25,
      ),
      trailing: CupertinoSwitch(
        value: value,
        onChanged: onChanged,
      ),
      onTap: enabled ? () => onChanged!(!value) : null,
    );

    if (!enabled) {
      return Opacity(opacity: 0.65, child: tile);
    }
    return tile;
  }
}

/// Route bergaya iOS yang lebih mulus untuk navigasi antar halaman pengaturan.
/// Menggunakan durasi yang lebih responsif dan `RepaintBoundary` agar seluruh
/// layar (termasuk `GlassAppBar`) dirasterisasi sebagai satu layer GPU saat
/// animasi push/pop atau swipe-back.
class IosSettingsPageRoute<T> extends CupertinoPageRoute<T> {
  IosSettingsPageRoute({
    required super.builder,
    super.title,
    super.settings,
    super.maintainState = true,
    super.fullscreenDialog = false,
    super.allowSnapshotting = true,
    super.barrierDismissible = false,
  });

  @override
  Duration get transitionDuration => const Duration(milliseconds: 320);

  @override
  Duration get reverseTransitionDuration => const Duration(milliseconds: 300);

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      RepaintBoundary(child: child),
    );
  }
}
