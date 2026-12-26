import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoIcons, CupertinoPageRoute, CupertinoSwitch;
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/providers/app_providers.dart';
import '../../core/storage/local_storage.dart';
import '../../shared/widgets/cached_cover.dart';
import '../../shared/widgets/error_view.dart';
import '../../shared/widgets/glass_modal_style.dart';
import 'supported_domains_screen.dart';
import 'widgets/ios_settings_widgets.dart';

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

    BuildContext? dialogContext;
    showGlassCompactDialog<void>(
      context: context,
      barrierDismissible: true,
      content: Builder(
        builder: (dialogCtx) {
          dialogContext = dialogCtx;
          final theme = Theme.of(dialogCtx);
          return Column(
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
                        fontSize: 15,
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
                        CupertinoPageRoute(builder: (_) => const SupportedDomainsScreen()),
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
          );
        },
      ),
      actions: [
        GlassCompactDialogAction(
          label: 'Selengkapnya',
          onPressed: () {
            final ctx = dialogContext;
            if (ctx != null && ctx.mounted) Navigator.pop(ctx);
            Navigator.push(
              context,
              CupertinoPageRoute(builder: (_) => const SupportedDomainsScreen()),
            );
          },
        ),
        GlassCompactDialogAction(
          label: 'Mengerti',
          isPrimary: true,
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
    final palette = IosSettingsPalette.of(context);
    final sourcesAsync = ref.watch(sourcesListProvider);
    final isHandleLinks = LocalStorage.isHandleLinksEnabled();

    return IosSettingsScaffold(
      title: 'Sumber Manga',
      children: [
        const IosSettingsSectionHeader('Tautan & Eksternal'),
        IosSettingsGroup(
          children: [
            IosSettingsSwitchTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.link,
                color: Color(0xFF007AFF),
              ),
              title: 'Penanganan Tautan Web (Handle Links)',
              subtitle: 'Buka URL manga yang didukung langsung di dalam aplikasi',
              value: isHandleLinks,
              onChanged: (val) async {
                await LocalStorage.setHandleLinksEnabled(val);
                setState(() {});
              },
            ),
            IosSettingsTile(
              leading: const IosSettingsIconBadge(
                icon: CupertinoIcons.globe,
                color: Color(0xFF32ADE6),
              ),
              title: 'Daftar domain & bantuan',
              subtitle: 'Lihat situs web manga yang didukung oleh aplikasi',
              onTap: _showHandleLinksDialog,
            ),
          ],
        ),

        const SizedBox(height: 24),

        IosSettingsSectionHeader(
          'Kelola Sumber (Manage Sources)',
          trailing: Text(
            'Aktifkan / Pin',
            style: TextStyle(fontSize: 12, color: palette.subtitleColor),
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

            return IosSettingsGroup(
              dividerIndent: 68,
              children: sources.map((source) {
                final isEnabled = LocalStorage.isSourceEnabled(source.id);
                final isPinned = LocalStorage.isSourcePinned(source.id);
                final initial =
                    source.name.isNotEmpty ? source.name[0].toUpperCase() : '?';

                Widget fallbackIcon() => Container(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant
                              .withValues(alpha: 0.35),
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
                    );

                return IosSettingsTile(
                  leading: SizedBox(
                    width: 38,
                    height: 38,
                    child: source.icon != null && source.icon!.isNotEmpty
                        ? ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: CachedCover(
                              imageUrl: source.icon!,
                              fit: BoxFit.contain,
                              placeholder: (context, url) =>
                                  const SizedBox.shrink(),
                              errorWidget: (context, url, error) =>
                                  fallbackIcon(),
                            ),
                          )
                        : fallbackIcon(),
                  ),
                  title: source.name,
                  titleColor: isEnabled
                      ? palette.titleColor
                      : palette.titleColor.withValues(alpha: 0.4),
                  subtitle: source.id,
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: Icon(
                          isPinned
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          size: 20,
                          color: isPinned
                              ? theme.colorScheme.primary
                              : palette.subtitleColor,
                        ),
                        tooltip:
                            isPinned ? 'Lepas sematan' : 'Sematkan ke atas',
                        onPressed: () async {
                          await LocalStorage.togglePinSource(source.id);
                          setState(() {});
                        },
                      ),
                      CupertinoSwitch(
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
      ],
    );
  }
}
