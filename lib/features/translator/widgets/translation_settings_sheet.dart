import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/translation_language.dart';
import '../providers/translator_settings_provider.dart';
import '../screens/import_translation_screen.dart';
import '../services/translation_cache_service.dart';

/// Bottom sheet for Manga Image Translation preferences backed by manga-api.
class TranslationSettingsSheet extends ConsumerStatefulWidget {
  const TranslationSettingsSheet({super.key});

  static Future<void> show(BuildContext context) {
    return showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) => const TranslationSettingsSheet(),
    );
  }

  @override
  ConsumerState<TranslationSettingsSheet> createState() =>
      _TranslationSettingsSheetState();
}

class _TranslationSettingsSheetState
    extends ConsumerState<TranslationSettingsSheet> {
  int _cacheBytes = 0;

  @override
  void initState() {
    super.initState();
    _loadCacheSize();
  }

  Future<void> _loadCacheSize() async {
    final bytes = await TranslationCacheService.instance.getCacheSizeBytes();
    if (mounted) {
      setState(() => _cacheBytes = bytes);
    }
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEnabled = ref.watch(autoTranslateEnabledProvider);
    final sourceLang = ref.watch(sourceLanguageProvider);
    final targetLang = ref.watch(targetLanguageProvider);
    final mode = ref.watch(translationModeProvider);
    final provider = ref.watch(translatorEngineProvider);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 16,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  margin: const EdgeInsets.only(bottom: 12),
                  decoration: BoxDecoration(
                    color: Colors.grey.withValues(alpha: 0.4),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              Row(
                children: [
                  Icon(Icons.translate_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Manga Image Translator',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  Switch(
                    value: isEnabled,
                    onChanged: (val) => ref
                        .read(autoTranslateEnabledProvider.notifier)
                        .setEnabled(val),
                  ),
                ],
              ),
              Text(
                'Terjemahkan gambar halaman manga langsung lewat endpoint manga-api tanpa API key AI.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 16),

              // Endpoint Provider Selector
              Text(
                'Endpoint Server',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: 'manga',
                      label: Text('TranslateManga', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: 'torii',
                      label: Text('Torii', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                    ButtonSegment(
                      value: 'runemanga',
                      label: Text('RuneManga', maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                  ],
                  selected: {provider},
                  onSelectionChanged: (val) {
                    ref
                        .read(translatorEngineProvider.notifier)
                        .setEngine(val.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // View Mode Toggle
              Text(
                'Mode Tampilan',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  segments: const [
                    ButtonSegment(
                      value: 'translated',
                      icon: Icon(Icons.translate_rounded, size: 16),
                      label: Text('Terjemahan'),
                    ),
                    ButtonSegment(
                      value: 'original',
                      icon: Icon(Icons.image_outlined, size: 16),
                      label: Text('Asli'),
                    ),
                  ],
                  selected: {mode},
                  onSelectionChanged: (val) {
                    ref
                        .read(translationModeProvider.notifier)
                        .setMode(val.first);
                  },
                ),
              ),
              const SizedBox(height: 16),

              // Languages
              Text(
                'Bahasa',
                style: theme.textTheme.labelMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  if (provider == 'torii' || provider == 'runemanga') ...[
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        initialValue: sourceLang.code,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: 'Dari',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        items: TranslationLanguage.sourceLanguages
                            .map((l) => DropdownMenuItem(
                                  value: l.code,
                                  child: Text(l.displayName,
                                      overflow: TextOverflow.ellipsis),
                                ))
                            .toList(),
                        onChanged: (val) {
                          if (val != null) {
                            ref
                                .read(sourceLanguageProvider.notifier)
                                .setLanguage(TranslationLanguage.fromCode(val));
                          }
                        },
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: targetLang.code,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: 'Ke Bahasa',
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      items: TranslationLanguage.targetLanguages
                          .map((l) => DropdownMenuItem(
                                value: l.code,
                                child: Text(l.displayName,
                                    overflow: TextOverflow.ellipsis),
                              ))
                          .toList(),
                      onChanged: (val) {
                        if (val != null) {
                          ref
                              .read(targetLanguageProvider.notifier)
                              .setLanguage(TranslationLanguage.fromCode(val));
                        }
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // Cache + Import Tools
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.cleaning_services_outlined),
                title: const Text('Cache Terjemahan',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: Text('Ukuran saat ini: ${_formatBytes(_cacheBytes)}',
                    style: const TextStyle(fontSize: 12)),
                trailing: TextButton(
                  onPressed: _cacheBytes == 0
                      ? null
                      : () async {
                          await TranslationCacheService.instance.clearAll();
                          await _loadCacheSize();
                          if (context.mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(
                                  content: Text('Cache terjemahan dibersihkan')),
                            );
                          }
                        },
                  child: const Text('Hapus'),
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.add_photo_alternate_outlined),
                title: const Text('Terjemahkan Gambar dari Galeri',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                subtitle: const Text(
                    'Pilih file gambar lokal untuk diterjemahkan via server',
                    style: TextStyle(fontSize: 12)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () {
                  Navigator.pop(context);
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => const ImportTranslationScreen(),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
