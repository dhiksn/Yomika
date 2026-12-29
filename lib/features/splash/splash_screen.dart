import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../core/storage/local_storage.dart';
import '../main/main_screen.dart';
import '../setup/setup_screen.dart';

/// Yomika splash screen ported directly from `yomika.html` using native
/// Flutter [CustomPainter] + [ImageFilter.blur] + contrast [ColorFilter]
/// (zero WebView overhead, 60/120fps, instant startup).
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.animationDuration = const Duration(milliseconds: 4100),
    this.postHoldDuration = const Duration(milliseconds: 120),
    this.fallbackDuration = const Duration(milliseconds: 900),
  });

  final Duration animationDuration;
  final Duration postHoldDuration;
  final Duration fallbackDuration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final _YomikaSplashData _data;
  bool _navigated = false;
  bool _reduceMotion = false;
  Timer? _completionTimer;

  @override
  void initState() {
    super.initState();
    _configureSystemBars();
    _data = _YomikaSplashData.build();
    _controller = AnimationController(
      vsync: this,
      duration: widget.animationDuration,
    );
    _controller.addStatusListener((status) {
      if (status == AnimationStatus.completed) {
        _scheduleNavigation(widget.postHoldDuration);
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final disableAnimations =
        MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    if (disableAnimations && !_reduceMotion) {
      _reduceMotion = true;
      _controller.value = 3100.0 / 4100.0;
      _scheduleNavigation(widget.fallbackDuration);
    } else if (!disableAnimations &&
        !_controller.isAnimating &&
        _controller.status == AnimationStatus.dismissed) {
      _controller.forward();
    }
  }

  void _configureSystemBars() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top],
    );
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Color(0xFF000000),
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarContrastEnforced: false,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }

  void _restoreAppSystemBars() {
    SystemChrome.setEnabledSystemUIMode(
      SystemUiMode.manual,
      overlays: [SystemUiOverlay.top],
    );
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
      ),
    );
  }

  void _scheduleNavigation(Duration delay) {
    _completionTimer?.cancel();
    _completionTimer = Timer(delay, _navigateToHome);
  }

  void _navigateToHome() {
    if (_navigated || !mounted) return;
    _navigated = true;

    _restoreAppSystemBars();

    final destination = LocalStorage.isFirstLaunch()
        ? const SetupScreen()
        : const MainScreen();

    Navigator.of(context).pushReplacement(
      PageRouteBuilder(
        pageBuilder: (context, animation, secondaryAnimation) => destination,
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.03),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
        transitionDuration: const Duration(milliseconds: 520),
      ),
    );
  }

  @override
  void dispose() {
    _completionTimer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = _controller.value * widget.animationDuration.inMilliseconds;
            final melt = 1.0 - _soft(_seg(t, 850, 1500));

            final Widget canvas = CustomPaint(
              painter: _YomikaSplashPainter(data: _data, t: t),
              size: Size.infinite,
            );

            if (melt > 0.002) {
              final contrast = 1.0 + 21.0 * melt;
              final offset = 127.5 * (1.0 - contrast);
              return ColoredBox(
                color: const Color(0xFF000000),
                child: ClipRect(
                  child: ColorFiltered(
                    colorFilter: ColorFilter.matrix(<double>[
                      contrast, 0, 0, 0, offset, //
                      0, contrast, 0, 0, offset, //
                      0, 0, contrast, 0, offset, //
                      0, 0, 0, 1, 0, //
                    ]),
                    child: ImageFiltered(
                      imageFilter: ui.ImageFilter.blur(
                        sigmaX: 7.0 * melt,
                        sigmaY: 7.0 * melt,
                        tileMode: TileMode.decal,
                      ),
                      child: canvas,
                    ),
                  ),
                ),
              );
            }

            return canvas;
          },
        ),
      ),
    );
  }
}

double _cl(double v) => v < 0.0 ? 0.0 : (v > 1.0 ? 1.0 : v);

double _io(double v) {
  if (v < 0.5) return 4.0 * v * v * v;
  final k = -2.0 * v + 2.0;
  return 1.0 - (k * k * k) / 2.0;
}

double _seg(double t, double a, double b) => _cl((t - a) / (b - a));

double _pulse(double p) {
  final s = math.sin(p * math.pi);
  return s * s;
}

double _soft(double p) => p * p * p * (p * (p * 6.0 - 15.0) + 10.0);

double _rnd(int i) {
  final s = math.sin(i * 91.7 + 13.3) * 43758.5453;
  return s - s.floorToDouble();
}

class _YomikaParticle {
  const _YomikaParticle({
    required this.targetX,
    required this.targetY,
    required this.startX,
    required this.startY,
    required this.delay,
  });

  final double targetX;
  final double targetY;
  final double startX;
  final double startY;
  final double delay;
}

class _YomikaSplashData {
  const _YomikaSplashData({
    required this.paths,
    required this.particles,
  });

  final List<Path> paths;
  final List<_YomikaParticle> particles;

  // Groups and horizontal pivot centers matching yomika.html:
  // G=[[0,1],[2],[3,4,5],[6],[7,8],[9,10]]
  // CX=[595,732,891,1002,1088,1198]
  static const List<List<int>> groups = [
    [0, 1],
    [2],
    [3, 4, 5],
    [6],
    [7, 8],
    [9, 10],
  ];
  static const List<double> centersX = [595, 732, 891, 1002, 1088, 1198];

  static _YomikaSplashData build() {
    // Exact geometry from yomika.html constant D:
    // 0: 'M548 212L594 308'
    // 1: 'M642 212L572 366'
    // 2: 'M732 211a49 49 0 1 1-.1 0'
    // 3: 'M830 309V212'
    // 4: 'M830 248C830 201 891 201 891 248V309'
    // 5: 'M891 248C891 201 952 201 952 248V309'
    // 6: 'M1002 212V309'
    // 7: 'M1052 156V309'
    // 8: 'M1122 212L1056 264L1124 309'
    // 9: 'M1198 211a49 49 0 1 0 .1 0'
    // 10: 'M1247 212V309'
    final paths = <Path>[
      Path()
        ..moveTo(548, 212)
        ..lineTo(594, 308),
      Path()
        ..moveTo(642, 212)
        ..lineTo(572, 366),
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(732, 260), radius: 49)),
      Path()
        ..moveTo(830, 309)
        ..lineTo(830, 212),
      Path()
        ..moveTo(830, 248)
        ..cubicTo(830, 201, 891, 201, 891, 248)
        ..lineTo(891, 309),
      Path()
        ..moveTo(891, 248)
        ..cubicTo(891, 201, 952, 201, 952, 248)
        ..lineTo(952, 309),
      Path()
        ..moveTo(1002, 212)
        ..lineTo(1002, 309),
      Path()
        ..moveTo(1052, 156)
        ..lineTo(1052, 309),
      Path()
        ..moveTo(1122, 212)
        ..lineTo(1056, 264)
        ..lineTo(1124, 309),
      Path()
        ..addOval(Rect.fromCircle(center: const Offset(1198, 260), radius: 49)),
      Path()
        ..moveTo(1247, 212)
        ..lineTo(1247, 309),
    ];

    final particles = <_YomikaParticle>[];
    var id = 0;
    for (final path in paths) {
      final metrics = path.computeMetrics().toList();
      if (metrics.isEmpty) continue;
      final metric = metrics.first;
      final totalLength = metric.length;
      for (var i = 0; i <= 48; i++) {
        if (i % 4 != 0) continue;
        final tangent = metric.getTangentForOffset(totalLength * i / 48.0);
        if (tangent == null) continue;
        id++;
        particles.add(
          _YomikaParticle(
            targetX: tangent.position.dx,
            targetY: tangent.position.dy,
            startX: 897.0 + (_rnd(id + 50) - 0.5) * 120.0,
            startY: -60.0 - _rnd(id + 9) * 200.0,
            delay: _rnd(id) * 300.0,
          ),
        );
      }
    }

    return _YomikaSplashData(paths: paths, particles: particles);
  }
}

class _YomikaSplashPainter extends CustomPainter {
  _YomikaSplashPainter({
    required this.data,
    required this.t,
  });

  final _YomikaSplashData data;
  final double t;

  static final Paint _bgPaint = Paint()..color = const Color(0xFF000000);
  static final Paint _strokePaint = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 28.0
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;
  static final Paint _fillPaint = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.fill;

  void _drawLetters(Canvas canvas, double alpha) {
    final paint = _strokePaint
      ..strokeWidth = 28.0
      ..color = alpha >= 1.0
          ? const Color(0xFFFFFFFF)
          : Color.fromRGBO(255, 255, 255, alpha);

    for (var i = 0; i < _YomikaSplashData.groups.length; i++) {
      final p = _seg(t, 1150.0 + i * 75.0, 2050.0 + i * 75.0);
      final oneMinusP = 1.0 - p;
      final j = math.sin(p * math.pi * 3.0) *
          (oneMinusP * oneMinusP) *
          _soft(_cl(p * 4.0));
      final cx = _YomikaSplashData.centersX[i];

      canvas.save();
      canvas.translate(cx, 309.0);
      canvas.scale(1.0 + j * 0.2, 1.0 - j * 0.26);
      canvas.translate(-cx, -309.0 - _pulse(_seg(p, 0.0, 0.7)) * 30.0);
      for (final k in _YomikaSplashData.groups[i]) {
        canvas.drawPath(data.paths[k], paint);
      }
      canvas.restore();
    }
  }

  void _drawIDot(Canvas canvas, double alpha) {
    final air = _seg(t, 2400.0, 3000.0);
    final q = _pulse(_seg(t, 2260.0, 2480.0)) * 0.4 +
        _pulse(_seg(t, 2940.0, 3160.0)) * 0.45;
    final up = math.sin(_soft(air) * math.pi);
    final st = _pulse(air) * 0.12;

    final paint = _fillPaint
      ..color = alpha >= 1.0
          ? const Color(0xFFFFFFFF)
          : Color.fromRGBO(255, 255, 255, alpha);

    canvas.save();
    canvas.translate(1002.0, 182.0 - 18.0 * (1.0 - q) - up * 105.0);
    canvas.scale(1.0 + q - st, 1.0 - q + st);
    canvas.drawCircle(Offset.zero, 18.0, paint);
    canvas.restore();
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, _bgPaint);

    final baseScale = math.min(size.width / 900.0, size.height / 400.0) *
        (0.96 + 0.04 * _soft(_seg(t, 0.0, 3200.0)));

    canvas.save();
    canvas.translate(
      size.width / 2.0 - 897.0 * baseScale,
      size.height / 2.0 - 260.0 * baseScale,
    );
    canvas.scale(baseScale, baseScale);

    // Exponential zoom into the letter "o" (3150..4100ms)
    final z = _soft(_seg(t, 3150.0, 4100.0));
    final k = math.pow(42.0, z).toDouble();
    final m = _soft(_seg(t, 3150.0, 3750.0));
    canvas.translate(732.0 + 165.0 * m, 260.0);
    canvas.scale(k, k);
    canvas.translate(-732.0, -260.0);

    if (t < 1500.0) {
      final radius = 16.0 * (1.0 - _soft(_seg(t, 950.0, 1450.0)));
      if (radius > 0.0) {
        _fillPaint.color = const Color(0xFFFFFFFF);
        for (final pt in data.particles) {
          final p = _io(_seg(t, pt.delay, pt.delay + 850.0));
          final x = pt.startX + (pt.targetX - pt.startX) * p;
          final y = pt.startY + (pt.targetY - pt.startY) * p;
          canvas.drawCircle(Offset(x, y), radius, _fillPaint);
        }
      }

      final alpha = _soft(_seg(t, 700.0, 1150.0));
      if (alpha > 0.001) {
        _drawLetters(canvas, alpha);
        _drawIDot(canvas, alpha);
      }
      canvas.restore();
      return;
    }

    final cut = _pulse(_seg(t, 1850.0, 2450.0));
    if (cut > 0.001) {
      for (final side in const [-1.0, 1.0]) {
        canvas.save();
        final clipY = side < 0 ? -200.0 : 700.0;
        final clipPath = Path()
          ..moveTo(300.0, 362.0)
          ..lineTo(1500.0, 158.0)
          ..lineTo(1500.0, clipY)
          ..lineTo(300.0, clipY)
          ..close();
        canvas.clipPath(clipPath);
        canvas.translate(side * cut * 46.0, -side * cut * 8.0);
        _drawLetters(canvas, 1.0);
        _drawIDot(canvas, 1.0);
        canvas.restore();
      }
    } else {
      _drawLetters(canvas, 1.0);
      _drawIDot(canvas, 1.0);
    }

    final l = _seg(t, 1750.0, 2250.0);
    if (l > 0.0 && l < 1.0) {
      final a = _soft(_cl(l * 1.7 - 0.7));
      final b = _soft(_cl(l * 1.7));
      final slashPaint = _strokePaint
        ..color = const Color(0xFFFFFFFF)
        ..strokeWidth = 5.0 * _pulse(l);
      canvas.drawLine(
        Offset(300.0 + 1200.0 * a, 362.0 - 204.0 * a),
        Offset(300.0 + 1200.0 * b, 362.0 - 204.0 * b),
        slashPaint,
      );
    }

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _YomikaSplashPainter oldDelegate) =>
      oldDelegate.t != t;
}
