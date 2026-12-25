import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/cached_cover.dart';
import '../../shared/widgets/error_view.dart';
import '../../shared/widgets/glass_overlay_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';
import 'supported_domains_screen.dart';

class SourcesSettingsScreen extends ConsumerStatefulWidget {
  const SourcesSettingsScreen({super.key});

  @override
  ConsumerState<SourcesSettingsScreen> createState() => _SourcesSettingsScreenState();
}

class _SourcesSettingsScreenState extends ConsumerState<SourcesSettingsScreen> {
  void _showHandleLinksDialog() {
    const previewCount = 3;
    final remainingCount = kSupportedDomains.length > previewCount
        ? kSupportedDomains.length - previewCount
        : 0;

    final scheme = Theme.of(context).colorScheme;
    BuildContext? dialogContext;
    GlassDialog.show<void>(
      context: context,
      barrierDismissible: true,
      settings: glassOverlaySettings(context),
      barrierColor: glassOverlayBarrierColor(context),
      maxWidth: 350,
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          final theme = Theme.of(dialogCtx);
          return Material(
            type: MaterialType.transparency,
            child: DefaultTextStyle(
              style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
                color: theme.colorScheme.onSurface,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.open_in_browser_rounded,
                        size: 20,
                        color: theme.colorScheme.onSurface,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Penanganan Tautan Web',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Aplikasi dapat secara otomatis mendeteksi dan membuka link URL manga dari peramban luar.',
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.3,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Beberapa domain yang didukung:',
                    style: TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 12.5,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                  const SizedBox(height: 6),
                  ...kSupportedDomains.take(previewCount).map(
                    (item) => Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('• ', style: TextStyle(fontSize: 12, height: 1.3, color: theme.colorScheme.onSurface)),
                          Expanded(
                            child: Text(
                              '${item.sourceName}: ${item.domains.join(' / ')}',
                              style: TextStyle(fontSize: 12, height: 1.3, color: theme.colorScheme.onSurface),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (remainingCount > 0)
                    Padding(
                      padding: const EdgeInsets.only(top: 2, bottom: 4),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(4),
                        onTap: () {
                          Navigator.pop(dialogCtx);
                          Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => const SupportedDomainsScreen()),
                          );
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Text(
                            'dan $remainingCount sumber lainnya (klik untuk melihat)...',
                            style: TextStyle(
                              fontSize: 12,
                              color: theme.colorScheme.primary,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ),
                  const SizedBox(height: 10),
                  Text(
                    'Pastikan pengaturan Android "Buka secara default" diizinkan untuk Yomika di info aplikasi.',
                    style: TextStyle(
                      fontSize: 11.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
      actions: [
        GlassDialogAction(
          label: 'Selengkapnya',
          foregroundColor: scheme.primary,
          onPressed: () {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SupportedDomainsScreen()),
            );
          },
        ),
        GlassDialogAction(
          label: 'Mengerti',
          tintColor: scheme.primary,
          foregroundColor: scheme.onPrimary,
          onPressed: () {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
          },
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final sourcesAsync = ref.watch(sourcesListProvider);
    final isHandleLinks = LocalStorage.isHandleLinksEnabled();

    final colorScheme = theme.colorScheme;
    return GlassPageScaffold(
      appBar: GlassAppBar(
        centerTitle: false,
        toolbarHeight: kToolbarHeight,
        surfaceStyle: GlassAppBarSurfaceStyle.fullBlur,
        automaticSurfaceVisibility: false,
        backdropTint: colorScheme.surface.withValues(alpha: 0.86),
        bottomBorder: BorderSide(
          color: colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          color: colorScheme.onSurface,
          tooltip: MaterialLocalizations.of(context).backButtonTooltip,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          'Sumber Manga',
          style: theme.appBarTheme.titleTextStyle,
        ),
      ),
      body: ListView(
        children: [
          // Penanganan Tautan Web
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
            child: Text(
              'Tautan & Eksternal',
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 13,
                color: theme.colorScheme.primary,
              ),
            ),
          ),
          SwitchListTile(
            secondary: const Icon(Icons.link_rounded),
            title: const Text('Penanganan Tautan Web (Handle Links)'),
            subtitle: const Text('Buka URL manga yang didukung langsung di dalam aplikasi'),
            value: isHandleLinks,
            onChanged: (val) async {
              await LocalStorage.setHandleLinksEnabled(val);
              setState(() {});
            },
          ),
          ListTile(
            leading: const SizedBox(width: 24),
            title: const Text('Daftar domain & bantuan'),
            subtitle: const Text('Lihat situs web manga yang didukung oleh aplikasi'),
            trailing: const Icon(Icons.info_outline_rounded, size: 20),
            onTap: _showHandleLinksDialog,
          ),

          const Divider(height: 24),

          // Kelola Sumber
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Kelola Sumber (Manage Sources)',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: theme.colorScheme.primary,
                  ),
                ),
                Text(
                  'Aktifkan / Pin',
                  style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                ),
              ],
            ),
          ),

          sourcesAsync.when(
            data: (sources) {
              if (sources.isEmpty) {
                return const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: Text('Tidak ada sumber tersedia')),
                );
              }

              return Column(
                children: sources.map((source) {
                  final isEnabled = LocalStorage.isSourceEnabled(source.id);
                  final isPinned = LocalStorage.isSourcePinned(source.id);

                  final initial = source.name.isNotEmpty ? source.name[0].toUpperCase() : '?';

                  return ListTile(
                    leading: SizedBox(
                      width: 40,
                      height: 40,
                      child: source.icon != null && source.icon!.isNotEmpty
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: CachedCover(
                                imageUrl: source.icon!,
                                fit: BoxFit.contain,
                                placeholder: (context, url) => const SizedBox.shrink(),
                                errorWidget: (context, url, error) => Container(
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.surfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(8),
                                    border: Border.all(
                                      color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                                      width: 1,
                                    ),
                                  ),
                                  child: Center(
                                    child: Text(
                                      initial,
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        color: theme.colorScheme.primary,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            )
                          : Container(
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHigh,
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
                                  width: 1,
                                ),
                              ),
                              child: Center(
                                child: Text(
                                  initial,
                                  style: TextStyle(
                                    fontWeight: FontWeight.bold,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                              ),
                            ),
                    ),
                    title: Text(
                      source.name,
                      style: TextStyle(
                        fontWeight: isPinned ? FontWeight.bold : FontWeight.w500,
                        color: isEnabled ? null : theme.colorScheme.onSurface.withValues(alpha: 0.4),
                      ),
                    ),
                    subtitle: Text(
                      source.id,
                      style: TextStyle(fontSize: 12, color: theme.colorScheme.onSurfaceVariant),
                    ),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          icon: Icon(
                            isPinned ? Icons.push_pin : Icons.push_pin_outlined,
                            size: 20,
                            color: isPinned ? theme.colorScheme.primary : theme.colorScheme.onSurfaceVariant,
                          ),
                          tooltip: isPinned ? 'Lepas sematan' : 'Sematkan ke atas',
                          onPressed: () async {
                            await LocalStorage.togglePinSource(source.id);
                            setState(() {});
                          },
                        ),
                        Switch(
                          value: isEnabled,
                          onChanged: (val) async {
                            await LocalStorage.setSourceEnabled(source.id, val);
                            setState(() {});
                          },
                        ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
            loading: () => const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, stack) => Padding(
              padding: const EdgeInsets.all(16),
              child: ErrorView(
                message: err.toString(),
                onRetry: () => ref.invalidate(sourcesListProvider),
              ),
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
