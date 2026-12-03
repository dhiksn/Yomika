import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Wrapper untuk setiap halaman webtoon.
///
/// Melaporkan tinggi layout via [onHeightChanged] hanya saat ukuran benar-benar
/// berubah menggunakan [_SizeReporter] — sebuah [RenderObject] tipis yang
/// override [performLayout] untuk membandingkan ukuran lama vs baru.
/// Ini jauh lebih efisien dari LayoutBuilder+addPostFrameCallback yang
/// mendaftarkan callback setiap rebuild.
///
/// [AutomaticKeepAliveClientMixin] memastikan halaman yang sudah di-render
/// tetap di memory saat keluar viewport.
class WebtoonPageFrame extends StatefulWidget {
  final Widget child;
  final ValueChanged<double>? onHeightChanged;

  const WebtoonPageFrame({
    super.key,
    required this.child,
    this.onHeightChanged,
  });

  @override
  State<WebtoonPageFrame> createState() => _WebtoonPageFrameState();
}

class _WebtoonPageFrameState extends State<WebtoonPageFrame>
    with AutomaticKeepAliveClientMixin {

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return _SizeReporterWidget(
      onHeightChanged: widget.onHeightChanged,
      child: widget.child,
    );
  }
}

/// Widget yang melaporkan perubahan tinggi via RenderObject custom.
/// Hanya fire callback saat tinggi benar-benar berubah — tidak ada
/// overhead addPostFrameCallback per rebuild.
class _SizeReporterWidget extends SingleChildRenderObjectWidget {
  final ValueChanged<double>? onHeightChanged;

  const _SizeReporterWidget({
    required this.onHeightChanged,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) {
    return _SizeReporterRenderBox(onHeightChanged: onHeightChanged);
  }

  @override
  void updateRenderObject(BuildContext context, _SizeReporterRenderBox renderObject) {
    renderObject.onHeightChanged = onHeightChanged;
  }
}

class _SizeReporterRenderBox extends RenderProxyBox {
  ValueChanged<double>? onHeightChanged;

  /// Tinggi dari layout terakhir yang sudah dilaporkan.
  double _lastReportedHeight = 0;

  /// Lebar constraint terakhir. Jika lebar berubah (rotasi/resize), reset
  /// _lastReportedHeight agar pengukuran baru selalu dilaporkan.
  double _lastConstraintWidth = 0;

  _SizeReporterRenderBox({this.onHeightChanged});

  @override
  void performLayout() {
    super.performLayout();
    final h = size.height;
    final w = constraints.maxWidth;

    // Reset lastReportedHeight jika constraint width berubah (rotasi layar
    // atau perubahan ukuran window). Ini memastikan _pageHeights di-update
    // ke tinggi yang sesuai dengan layout width yang baru.
    if (w != _lastConstraintWidth) {
      _lastConstraintWidth = w;
      _lastReportedHeight = 0;
    }

    if (h > 0 && h != _lastReportedHeight) {
      _lastReportedHeight = h;
      // Fire setelah layout phase selesai agar tidak re-entrant
      WidgetsBinding.instance.addPostFrameCallback((_) {
        onHeightChanged?.call(h);
      });
    }
  }
}
