import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

/// A widget that safely renders exceptionally tall webtoon/manga images.
///
/// Mobile GPUs have hardware texture size limits (typically 4096 or 8192 px).
/// When an image taller than this limit (e.g. 24,000+ px from Softkomik or Webtoon)
/// is uploaded as a single texture to the GPU, the driver clamps its height to 4096 px
/// while keeping the original width, causing the image to appear squished/gepeng horizontally.
///
/// [WebtoonSafeImage] detects when an image's height exceeds [maxSliceHeight] (default 3000 px)
/// and seamlessly slices it into smaller vertical chunks using synchronous canvas rendering,
/// then stacks them vertically. This guarantees 100% accurate aspect ratio without any distortion.
class WebtoonSafeImage extends StatefulWidget {
  final ImageProvider imageProvider;
  final BoxFit fit;
  final double? width;
  final FilterQuality filterQuality;
  final double placeholderHeight;
  final VoidCallback? onReady;
  final ValueChanged<Size>? onImageSize;
  final ValueListenable<bool>? isScrolling;

  const WebtoonSafeImage({
    super.key,
    required this.imageProvider,
    this.fit = BoxFit.fitWidth,
    this.width,
    this.filterQuality = FilterQuality.low,
    this.placeholderHeight = 0.0,
    this.onReady,
    this.onImageSize,
    this.isScrolling,
  });

  @override
  State<WebtoonSafeImage> createState() => _WebtoonSafeImageState();
}

class _WebtoonSafeImageState extends State<WebtoonSafeImage> {
  ImageStream? _imageStream;
  ImageStreamListener? _listener;
  ImageProvider? _resolvedProvider;
  List<ui.Image>? _slices;
  bool _hasError = false;
  int _generation = 0;

  /// Safe height threshold in pixels for modern mobile GPUs (OpenGL ES 3.0+ guarantees >= 8192 px).
  /// Images up to [sliceTriggerHeight] render directly as a single texture without GPU `toImage`
  /// re-rasterization, eliminating 60–96ms raster stalls while scrolling uncached webtoon chapters.
  static const int sliceTriggerHeight = 8192;
  static const int maxSliceHeight = 3800;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_resolvedProvider != widget.imageProvider) {
      _resolveImage();
    }
  }

  @override
  void didUpdateWidget(covariant WebtoonSafeImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageProvider != widget.imageProvider) {
      // Keep existing slices visible while resolving replacement image to avoid height collapse/flicker.
      _resolveImage();
    }
  }

  void _resolveImage() {
    _stopListening();
    _generation++;
    _hasError = false;
    _resolvedProvider = widget.imageProvider;
    final ImageStream newStream = widget.imageProvider.resolve(createLocalImageConfiguration(context));
    _listener = ImageStreamListener(
      _handleImageFrame,
      onError: (exception, stackTrace) {
        debugPrint('[WebtoonSafeImage] Error resolving image: $exception');
        if (mounted) {
          setState(() => _hasError = true);
        }
        _notifyReady();
      },
    );
    _imageStream = newStream;
    newStream.addListener(_listener!);
  }

  void _stopListening() {
    if (_imageStream != null && _listener != null) {
      _imageStream!.removeListener(_listener!);
      _imageStream = null;
      _listener = null;
    }
  }

  void _disposeSlices() {
    if (_slices != null) {
      for (final slice in _slices!) {
        slice.dispose();
      }
      _slices = null;
    }
  }

  void _notifyReady() {
    if (widget.onReady == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.onReady?.call();
    });
  }

  Future<void> _handleImageFrame(ImageInfo info, bool synchronousCall) async {
    if (!mounted) return;
    final fullImage = info.image;
    if (fullImage.width > 0 && fullImage.height > 0) {
      widget.onImageSize?.call(
        Size(fullImage.width.toDouble(), fullImage.height.toDouble()),
      );
    }

    // Pages within GPU texture limit (<= 8192 px) render directly without GPU slicing
    if (fullImage.height <= sliceTriggerHeight) {
      final clone = fullImage.clone();
      if (!mounted) {
        clone.dispose();
        return;
      }
      if (synchronousCall) {
        _disposeSlices();
        _slices = [clone];
      } else {
        setState(() {
          _disposeSlices();
          _slices = [clone];
        });
      }
      _notifyReady();
      return;
    }

    // Oversized webtoon strips that exceed GPU texture limits (causing squashed/gepeng distortion).
    // Clone source image across async frames and use async picture.toImage so we never
    // block the Dart UI / Android input thread with synchronous rasterization while scrolling.
    final int gen = _generation;
    final sourceClone = fullImage.clone();
    final totalH = sourceClone.height;
    final w = sourceClone.width;
    final slices = <ui.Image>[];
    bool slicingFailed = false;

    try {
      for (int y = 0; y < totalH; y += maxSliceHeight) {
        if (!mounted || gen != _generation) {
          for (final s in slices) {
            s.dispose();
          }
          return;
        }
        if (slices.isNotEmpty) {
          // Yield one frame so touch/scroll stays responsive without stalling image slicing
          await SchedulerBinding.instance.endOfFrame;
          if (!mounted || gen != _generation) {
            for (final s in slices) {
              s.dispose();
            }
            return;
          }
        }
        final h = (y + maxSliceHeight > totalH) ? (totalH - y) : maxSliceHeight;
        final recorder = ui.PictureRecorder();
        final canvas = Canvas(recorder, Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()));
        canvas.drawImageRect(
          sourceClone,
          Rect.fromLTWH(0, y.toDouble(), w.toDouble(), h.toDouble()),
          Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()),
          Paint()..filterQuality = widget.filterQuality,
        );
        final picture = recorder.endRecording();
        try {
          final sliceImg = await picture.toImage(w, h);
          if (!mounted || gen != _generation) {
            sliceImg.dispose();
            for (final s in slices) {
              s.dispose();
            }
            return;
          }
          slices.add(sliceImg);
        } catch (e) {
          debugPrint('[WebtoonSafeImage] Slice toImage failed ($w x $h): $e');
          slicingFailed = true;
          for (final s in slices) {
            s.dispose();
          }
          slices.clear();
          break;
        } finally {
          picture.dispose();
        }
      }
      if (slicingFailed || slices.isEmpty) {
        slices.add(sourceClone.clone());
      }
    } finally {
      sourceClone.dispose();
    }

    if (!mounted || gen != _generation) {
      for (final s in slices) {
        s.dispose();
      }
      return;
    }

    setState(() {
      _disposeSlices();
      _slices = slices;
    });
    _notifyReady();
  }

  @override
  void dispose() {
    _generation++;
    _stopListening();
    _disposeSlices();
    super.dispose();
  }

  /// Tall webtoon strips can reserve tens of thousands of pixels of height.
  /// Content centered inside that box ends up far below the screen, so the
  /// reader only sees a blank dark rectangle while the bitmap is being
  /// decoded/sliced. Pin the [child] to the center of the first viewport-tall
  /// slice of the placeholder instead, so the loading/error indicator stays
  /// visible for super-tall pages.
  Widget _buildPinnedPlaceholder(double height, Widget child) {
    final double viewportHeight = MediaQuery.sizeOf(context).height;
    final double areaHeight =
        (height.isFinite && height > 0 && height < viewportHeight)
            ? height
            : viewportHeight;
    return Container(
      width: widget.width,
      height: height,
      color: const Color(0xFF101010),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          height: areaHeight,
          child: Center(child: child),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_hasError) {
      return _buildPinnedPlaceholder(
        widget.placeholderHeight > 0 ? widget.placeholderHeight : 280,
        const Icon(Icons.broken_image_outlined, color: Colors.white38, size: 36),
      );
    }

    final slices = _slices;
    if (slices == null || slices.isEmpty) {
      const spinner = SizedBox(
        width: 28,
        height: 28,
        child: CircularProgressIndicator(
          strokeWidth: 2.5,
          color: Colors.white54,
        ),
      );
      final gatedSpinner = widget.isScrolling == null
          ? spinner
          : ValueListenableBuilder<bool>(
              valueListenable: widget.isScrolling!,
              builder: (context, scrolling, child) => TickerMode(
                enabled: !scrolling,
                child: child!,
              ),
              child: spinner,
            );
      return _buildPinnedPlaceholder(
        widget.placeholderHeight > 0 ? widget.placeholderHeight : 700.0,
        gatedSpinner,
      );
    }

    if (slices.length == 1) {
      return RepaintBoundary(
        child: RawImage(
          image: slices.first,
          fit: widget.fit,
          width: widget.width,
          filterQuality: widget.filterQuality,
        ),
      );
    }

    return RepaintBoundary(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: slices.map((slice) {
          return RawImage(
            image: slice,
            fit: widget.fit,
            width: widget.width,
            filterQuality: widget.filterQuality,
          );
        }).toList(),
      ),
    );
  }
}
