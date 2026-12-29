import 'dart:io';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_cache_manager/flutter_cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/network/parser_channel.dart';
import '../../../core/storage/cover_cache_manager.dart';
import '../providers/translator_settings_provider.dart';
import 'translated_page_overlay.dart';

/// Lightweight wrapper that automatically provides the cached or local page image file
/// to [TranslatedPageOverlay] without altering the underlying image rendering.
class ReaderPageTranslatorWrapper extends ConsumerStatefulWidget {
  final String pageUrl;
  final String pageKey;
  final BoxFit fit;
  final Widget child;

  const ReaderPageTranslatorWrapper({
    super.key,
    required this.pageUrl,
    required this.pageKey,
    this.fit = BoxFit.contain,
    required this.child,
  });

  @override
  ConsumerState<ReaderPageTranslatorWrapper> createState() =>
      _ReaderPageTranslatorWrapperState();
}

class _ReaderPageTranslatorWrapperState
    extends ConsumerState<ReaderPageTranslatorWrapper> {
  File? _resolvedFile;
  bool _isResolving = false;

  @override
  void initState() {
    super.initState();
    _checkAndResolveFile();
  }

  @override
  void didUpdateWidget(covariant ReaderPageTranslatorWrapper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.pageUrl != widget.pageUrl) {
      _resolvedFile = null;
      _checkAndResolveFile();
    }
  }

  Future<void> _checkAndResolveFile() async {
    final isEnabled = ref.read(autoTranslateEnabledProvider) ||
        ref.read(selectedTranslatePagesProvider).contains(widget.pageKey);
    if (!isEnabled || _isResolving) return;

    final url = widget.pageUrl.trim();
    if (url.isEmpty) return;

    if (ParserChannel.hasScrambleParam(url)) {
      final cachedPath = ParserChannel.getCachedDescrambledPath(url);
      if (cachedPath != null && cachedPath.isNotEmpty) {
        final f = File(cachedPath);
        if (f.existsSync()) {
          if (mounted) setState(() => _resolvedFile = f);
          return;
        }
      }
      _isResolving = true;
      try {
        final path = await ParserChannel.fetchDescrambledImage(url);
        if (path != null && path.isNotEmpty) {
          final f = File(path);
          if (mounted && f.existsSync()) {
            setState(() => _resolvedFile = f);
          }
        }
      } catch (_) {
      } finally {
        _isResolving = false;
      }
      return;
    }

    // Check if it's already a local file
    if (url.startsWith('/') || url.startsWith('file://')) {
      final f = File(url.replaceFirst('file://', ''));
      if (f.existsSync()) {
        if (mounted) setState(() => _resolvedFile = f);
        return;
      }
    }

    _isResolving = true;
    try {
      final cacheManager = MangaCoverCacheManager.instance;
      final fileInfo = await cacheManager.getFileFromCache(url) ??
          await DefaultCacheManager().getFileFromCache(url);
      if (fileInfo != null && fileInfo.file.existsSync()) {
        if (mounted) {
          setState(() {
            _resolvedFile = fileInfo.file;
            _isResolving = false;
          });
        }
        return;
      }

      // If not yet cached, attempt to fetch file in background
      final downloaded = await cacheManager.getSingleFile(url);
      if (mounted && downloaded.existsSync()) {
        setState(() {
          _resolvedFile = downloaded;
          _isResolving = false;
        });
      }
    } catch (_) {
      // Background resolution error is harmless — page still displays normally
    } finally {
      _isResolving = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final isAutoEnabled = ref.watch(autoTranslateEnabledProvider);
    final isSelected = isAutoEnabled
        ? false
        : ref.watch(
            selectedTranslatePagesProvider
                .select((s) => s.isNotEmpty && s.contains(widget.pageKey)),
          );
    final isEnabled = isAutoEnabled || isSelected;

    if (!isEnabled) {
      return widget.child;
    }

    // Trigger file resolution if not yet resolved
    if (_resolvedFile == null && !_isResolving) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _checkAndResolveFile();
      });
    }

    if (_resolvedFile == null) {
      return widget.child;
    }

    return TranslatedPageOverlay(
      imageFile: _resolvedFile,
      pageKey: widget.pageKey,
      fit: widget.fit,
      child: widget.child,
    );
  }
}
