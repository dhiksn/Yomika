import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/storage/local_storage.dart';
import '../../core/services/sync_service.dart';
import '../../shared/widgets/glass_overlay_style.dart';
import '../../shared/widgets/glass_page_scaffold.dart';

class CategoryEditScreen extends StatefulWidget {
  final String? initialName;

  const CategoryEditScreen({
    super.key,
    this.initialName,
  });

  @override
  State<CategoryEditScreen> createState() => _CategoryEditScreenState();
}

class _CategoryEditScreenState extends State<CategoryEditScreen> {
  late final TextEditingController _nameController;
  bool _checkNewChapters = true;
  bool _showOnShelf = true;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.initialName ?? '');

    if (widget.initialName != null) {
      final meta = LocalStorage.getCategoryDetails(widget.initialName!);
      _checkNewChapters = meta['checkNewChapters'] as bool? ?? true;
      _showOnShelf = meta['showOnShelf'] as bool? ?? true;
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) return;

    if (widget.initialName == null) {
      // Create new category
      await LocalStorage.addFavoriteCategory(name);
      await LocalStorage.saveCategoryDetails(name,
        checkNewChapters: _checkNewChapters,
        showOnShelf: _showOnShelf,
      );
    } else {
      // Edit existing category
      if (widget.initialName != name) {
        await LocalStorage.renameFavoriteCategory(widget.initialName!, name);
      }
      await LocalStorage.saveCategoryDetails(name,
        checkNewChapters: _checkNewChapters,
        showOnShelf: _showOnShelf,
      );
    }

    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  Future<void> _confirmDelete() async {
    if (widget.initialName == null) return;
    final catName = widget.initialName!;
    final deleted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      barrierColor: glassOverlayBarrierColor(context),
      builder: (_) => _DeleteCategoryDialog(
        catName: catName,
        onDelete: () async {
          final modeId = LocalStorage.getActiveContentModeId();

          // 1. Hapus dari database lokal & reassign komik & catat tombstone
          await LocalStorage.deleteFavoriteCategory(catName, modeId: modeId);

          // 2. Hapus langsung di server jika terhubung
          if (LocalStorage.isSyncLoggedIn() && LocalStorage.isSyncFavoritesEnabled()) {
            try {
              await SyncService.deleteCategoryOnServer(catName, modeId: modeId);
            } catch (_) {}
          }
        },
      ),
    );
    if (deleted == true && mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEditing = widget.initialName != null;
    final isSaveEnabled = _nameController.text.trim().isNotEmpty;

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
          icon: const Icon(Icons.close_rounded),
          color: colorScheme.onSurface,
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          isEditing ? 'Sunting kategori' : 'Kategori baru',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: 18,
            color: colorScheme.onSurface,
          ),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 14),
            child: FilledButton(
              style: FilledButton.styleFrom(
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 0),
                minimumSize: const Size(0, 36),
              ),
              onPressed: isSaveEnabled ? _save : null,
              child: const Text(
                'Simpan',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 1. Nama Input Field
            TextField(
              controller: _nameController,
              autofocus: !isEditing,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: 'Nama',
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 16),

            // 2. Periksa bab baru Switch
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Text(
                    'Periksa bab baru',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  Switch(
                    value: _checkNewChapters,
                    onChanged: (val) => setState(() => _checkNewChapters = val),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),

            // 4. Tampilkan di Rak Switch
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  const Text(
                    'Tampilkan di Rak',
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                  ),
                  const Spacer(),
                  Switch(
                    value: _showOnShelf,
                    onChanged: (val) => setState(() => _showOnShelf = val),
                  ),
                ],
              ),
            ),

            if (isEditing) ...[
              const SizedBox(height: 48),
              Center(
                child: TextButton.icon(
                  onPressed: _confirmDelete,
                  icon: Icon(Icons.delete_outline_rounded, color: theme.colorScheme.error),
                  label: Text(
                    'Hapus kategori',
                    style: TextStyle(
                      color: theme.colorScheme.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 15,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _DeleteCategoryDialog extends StatefulWidget {
  final String catName;
  final Future<void> Function() onDelete;

  const _DeleteCategoryDialog({
    required this.catName,
    required this.onDelete,
  });

  @override
  State<_DeleteCategoryDialog> createState() => _DeleteCategoryDialogState();
}

class _DeleteCategoryDialogState extends State<_DeleteCategoryDialog> {
  bool _isDeleting = false;

  Future<void> _delete() async {
    setState(() => _isDeleting = true);
    await widget.onDelete();
    if (!mounted) return;
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return GlassDialog(
      settings: glassOverlaySettings(context),
      maxWidth: 340,
      content: Material(
        type: MaterialType.transparency,
        child: DefaultTextStyle(
          style: (theme.textTheme.bodyMedium ?? const TextStyle()).copyWith(
            color: scheme.onSurface,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.delete_outline_rounded,
                    color: scheme.error,
                    size: 22,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Hapus Kategori',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: scheme.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Yakin ingin menghapus kategori "${widget.catName}"?\n\nKomik di dalamnya akan tetap tersimpan di koleksi utama tanpa kategori.',
                style: TextStyle(
                  fontSize: 13,
                  height: 1.35,
                  color: scheme.onSurface,
                ),
              ),
              if (_isDeleting) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Menghapus dari perangkat & server...',
                        style: TextStyle(
                          fontSize: 12,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        GlassDialogAction(
          label: 'Batal',
          foregroundColor: scheme.primary,
          onPressed: _isDeleting ? null : () => Navigator.pop(context),
        ),
        GlassDialogAction(
          label: 'Hapus',
          tintColor: scheme.error,
          foregroundColor: scheme.onError,
          onPressed: _isDeleting ? null : _delete,
        ),
      ],
    );
  }
}
