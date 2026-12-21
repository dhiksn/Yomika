import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:rive/rive.dart';

import '../../core/storage/local_storage.dart';
import '../main/main_screen.dart';
import '../setup/setup_screen.dart';

/// Yomika splash screen powered by **Rive 0.14.x (Rive Native)**.
///
/// Expected asset:
///   `assets/rive/yomika_splash.riv`
///   Artboard: `YomikaSplash` (960 x 320, transparent background)
///   State Machine: `YomikaSplashSM`
class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    this.rivAssetPath = 'assets/rive/yomika_splash.riv',
    this.fallbackImagePath = 'assets/images/yomika_logo_transparent.png',
    this.artboardName = 'YomikaSplash',
    this.stateMachineName = 'YomikaSplashSM',
    this.animationDuration = const Duration(milliseconds: 4600),
    this.postHoldDuration = const Duration(milliseconds: 220),
    this.fallbackDuration = const Duration(milliseconds: 1200),
  });

  final String rivAssetPath;
  final String fallbackImagePath;
  final String artboardName;
  final String stateMachineName;
  final Duration animationDuration;
  final Duration postHoldDuration;
  final Duration fallbackDuration;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  late final FileLoader _fileLoader;
  bool _navigated = false;
  Timer? _completionTimer;

  @override
  void initState() {
    super.initState();
    _configureSystemBars();
    _fileLoader = FileLoader.fromAsset(
      widget.rivAssetPath,
      riveFactory: Factory.rive,
    );
  }

  void _configureSystemBars() {
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        systemNavigationBarColor: Color(0xFF000000),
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

  void _startCompletionTimer({bool failed = false}) {
    _completionTimer?.cancel();
    final reduceMotion =
        mounted ? (MediaQuery.maybeOf(context)?.disableAnimations ?? false) : false;
    final wait = (failed || reduceMotion)
        ? widget.fallbackDuration
        : widget.animationDuration + widget.postHoldDuration;
    _completionTimer = Timer(wait, _navigateToHome);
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
    _fileLoader.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      child: Scaffold(
        backgroundColor: const Color(0xFF000000),
        body: SafeArea(
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28),
              child: AspectRatio(
                aspectRatio: 960 / 320,
                child: RiveWidgetBuilder(
                  fileLoader: _fileLoader,
                  artboardSelector: ArtboardSelector.byName(widget.artboardName),
                  stateMachineSelector:
                      StateMachineSelector.byName(widget.stateMachineName),
                  onLoaded: (_) => _startCompletionTimer(),
                  onFailed: (_, _) => _startCompletionTimer(failed: true),
                  builder: (context, state) => switch (state) {
                    RiveLoading() => const SizedBox.shrink(),
                    RiveFailed() => Image.asset(
                        widget.fallbackImagePath,
                        fit: BoxFit.contain,
                        errorBuilder: (_, _, _) => const Center(
                          child: Text(
                            'Yomika',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 42,
                              fontWeight: FontWeight.w400,
                              letterSpacing: 1.2,
                            ),
                          ),
                        ),
                      ),
                    RiveLoaded() => RiveWidget(
                        controller: state.controller,
                        fit: Fit.contain,
                      ),
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
