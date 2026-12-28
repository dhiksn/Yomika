import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

/// Passive DOM probe adapted from Kotatsu-Redo's CF_STATE_JS.
/// Returns:
/// - "ok"    : real page is visible and has content
/// - "error" : hard-blocked page
/// - "wait"  : still loading / challenge / interstitial
const String _kVerificationStateJs = r"""
(function(){
  try {
    var href = (document.location && document.location.href) || '';
    if (href === '' || href === 'about:blank') return 'wait';
    if (document.readyState !== 'interactive' && document.readyState !== 'complete') return 'wait';
    var t = (document.title || '').toLowerCase();
    var text = ((document.body && (document.body.innerText || document.body.textContent)) || '').toLowerCase();
    if (t.indexOf('attention required') !== -1 || t.indexOf('access denied') !== -1 ||
        text.indexOf('error 1020') !== -1 || text.indexOf('error 1015') !== -1 ||
        text.indexOf('you have been blocked') !== -1) return 'error';
    if (t.indexOf('just a moment') !== -1 || t.indexOf('un instant') !== -1 ||
        t.indexOf('einen moment') !== -1 || t.indexOf('un momento') !== -1 ||
        t.indexOf('один момент') !== -1 || t.indexOf('ddos protection') !== -1 ||
        t.indexOf('security check') !== -1) return 'wait';
    var challengeNodes = document.querySelectorAll(
      '#challenge-running, #challenge-stage, #challenge-container, #cf-challenge-running, ' +
      '.cf-browser-verification, #turnstile-wrapper, #cf-turnstile, .cf-turnstile-wrapper, ' +
      '#cf-please-wait, #challenge-error-title, #challenge-error-text, cf-turnstile, .cf-turnstile, ' +
      'form#challenge-form, form[action*="__cf_chl"], form[action*="challenge-platform"], ' +
      'iframe[src*="challenges.cloudflare.com"], iframe[src*="challenge-platform"], ' +
      'iframe[src*="cloudflare.com"], input[name="cf-turnstile-response"], ' +
      'input[name="cf_challenge_response"], [data-translate="challenge_headline"], .zone-name-title'
    );
    for (var i = 0; i < challengeNodes.length; i++) {
      var node = challengeNodes[i];
      var style = window.getComputedStyle(node);
      if (style.display === 'none' || style.visibility === 'hidden' || style.opacity === '0') continue;
      var rect = node.getBoundingClientRect();
      if (rect.width > 0 && rect.height > 0) return 'wait';
    }
    var phrases = [
      'melakukan verifikasi keamanan',
      'memverifikasi bahwa anda bukan bot',
      'verifikasi bahwa anda adalah manusia',
      'verifikasi keamanan', 'saya manusia',
      'verifying you are human', 'verify you are human',
      'checking if the site connection is secure',
      'enable javascript and cookies to continue',
      'please turn javascript on and reload the page',
      'performa dan keamanan oleh cloudflare',
      'performance & security by cloudflare'
    ];
    for (var j = 0; j < phrases.length; j++) {
      if (text.indexOf(phrases[j]) !== -1) return 'wait';
    }
    if (text.indexOf('ray id:') !== -1 && text.indexOf('cloudflare') !== -1) return 'wait';
    var body = document.body;
    if (!body) return 'wait';
    if (body.children.length === 0 && (body.textContent || '').trim().length === 0) return 'wait';
    return 'ok';
  } catch (e) { return 'wait'; }
})()
""";

/// Hidden-first WebView verification overlay, modeled after Kotatsu-Redo's
/// hidden CloudFlareHiddenActivity + visible manual fallback.
///
/// It starts rendered full-size at alpha 0.01 and non-interactive so Turnstile
/// still sees a real viewport while the app remains interactive in the
/// background. If automatic verification has not completed after 6 seconds,
/// the overlay reveals the verification page for manual interaction.
class WebViewVerificationScreen extends StatefulWidget {
  final String url;
  final String sourceName;
  final String? userAgent;
  final ValueChanged<bool> onFinished;

  const WebViewVerificationScreen({
    super.key,
    required this.url,
    required this.sourceName,
    required this.onFinished,
    this.userAgent,
  });

  @override
  State<WebViewVerificationScreen> createState() =>
      _WebViewVerificationScreenState();
}

class _WebViewVerificationScreenState extends State<WebViewVerificationScreen>
    with WidgetsBindingObserver {
  static const _channel = MethodChannel('org.dhiksn.yomika/manga');
  static const _requiredStablePasses = 3;
  static const _pollInterval = Duration(milliseconds: 700);
  static const _autoRevealDelay = Duration(seconds: 6);

  late final WebViewController _controller;
  Timer? _pollTimer;
  Timer? _revealTimer;
  int _consecutivePasses = 0;
  bool _finished = false;
  bool _probing = false;
  bool _revealed = false;
  bool _isLoading = true;
  String? _errorMessage;
  String _challengeState = 'wait';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (!mounted) return;
            setState(() {
              _isLoading = true;
              _errorMessage = null;
              _consecutivePasses = 0;
              _challengeState = 'wait';
            });
          },
          onPageFinished: (_) {
            if (!mounted) return;
            setState(() => _isLoading = false);
            _probe();
          },
          onWebResourceError: (error) {
            if (error.isForMainFrame != true || !mounted) return;
            setState(() {
              _isLoading = false;
              _errorMessage = error.description;
              _revealed = true;
            });
          },
        ),
      );
    final platformController = _controller.platform;
    if (platformController is AndroidWebViewController) {
      final cookieManager = WebViewCookieManager().platform;
      if (cookieManager is AndroidWebViewCookieManager) {
        cookieManager.setAcceptThirdPartyCookies(platformController, true);
      }
    }
    final ua = widget.userAgent?.trim();
    if (ua != null && ua.isNotEmpty) {
      _controller.setUserAgent(ua);
    }
    _controller.setBackgroundColor(const Color(0xFF000000));
    _controller.loadRequest(Uri.parse(widget.url));
    _pollTimer = Timer.periodic(_pollInterval, (_) => _probe());
    _revealTimer = Timer(_autoRevealDelay, () {
      if (!mounted || _finished) return;
      setState(() => _revealed = true);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _pollTimer?.cancel();
    _revealTimer?.cancel();
    super.dispose();
  }

  @override
  Future<bool> didPopRoute() async {
    if (_revealed && !_finished) {
      await _finish(false);
      return true;
    }
    return false;
  }

  Future<void> _probe() async {
    if (_finished || _probing || !mounted) return;
    _probing = true;
    try {
      final raw = await _controller.runJavaScriptReturningResult(
        _kVerificationStateJs,
      );
      if (!mounted || _finished) return;
      final state = _normalizeJsState(raw);
      if (state == 'ok') {
        _consecutivePasses++;
        if (_consecutivePasses >= _requiredStablePasses) {
          await _finish(true);
          return;
        }
      } else {
        _consecutivePasses = 0;
      }
      if (state != _challengeState && mounted) {
        setState(() => _challengeState = state);
      }
    } catch (_) {
      _consecutivePasses = 0;
    } finally {
      _probing = false;
    }
  }

  String _normalizeJsState(dynamic raw) {
    var value = raw?.toString().trim() ?? '';
    if (value.length >= 2 &&
        value.startsWith('"') &&
        value.endsWith('"')) {
      value = value.substring(1, value.length - 1);
    }
    if (value == 'ok' || value == 'error' || value == 'wait') return value;
    if (value.contains('"ok"')) return 'ok';
    if (value.contains('"error"')) return 'error';
    return 'wait';
  }

  Future<void> _finish(bool success) async {
    if (_finished) return;
    _finished = true;
    _pollTimer?.cancel();
    _revealTimer?.cancel();
    if (success) {
      // Persist the WebView's CookieManager cookies before OkHttp retries.
      try {
        await _channel.invokeMethod<bool>('flushCookies');
      } catch (_) {}
    }
    if (!mounted) return;
    widget.onFinished(success);
  }

  void _reload() {
    if (_finished) return;
    setState(() {
      _errorMessage = null;
      _isLoading = true;
      _consecutivePasses = 0;
      _challengeState = 'wait';
    });
    _controller.reload();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final uri = Uri.tryParse(widget.url);
    final host = uri?.host ?? '';

    return Positioned.fill(
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            ignoring: !_revealed,
            child: ColoredBox(
              color: _revealed
                  ? theme.scaffoldBackgroundColor
                  : Colors.transparent,
            ),
          ),
          IgnorePointer(
            ignoring: !_revealed,
            child: Opacity(
              opacity: _revealed ? 1.0 : 0.01,
              child: SizedBox.expand(
                child: WebViewWidget(
                  key: const ValueKey('webview-verification'),
                  controller: _controller,
                ),
              ),
            ),
          ),
          if (_revealed)
            Positioned.fill(
              child: Stack(
                children: [
                  Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    child: Material(
                      color: theme.colorScheme.surfaceContainerHigh,
                      elevation: 2,
                      child: SafeArea(
                        bottom: false,
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              height: 56,
                              child: Row(
                                children: [
                                  IconButton(
                                    icon: const Icon(Icons.close_rounded),
                                    tooltip: 'Tutup',
                                    onPressed: () => _finish(false),
                                  ),
                                  Expanded(
                                    child: Column(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Text(
                                          'Verifikasi Sumber',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                          ),
                                        ),
                                        Text(
                                          host.isNotEmpty
                                              ? '$host • ${widget.sourceName}'
                                              : widget.sourceName,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            color: theme
                                                .colorScheme
                                                .onSurfaceVariant,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  IconButton(
                                    icon: const Icon(Icons.refresh_rounded),
                                    tooltip: 'Muat Ulang',
                                    onPressed: _reload,
                                  ),
                                ],
                              ),
                            ),
                            if (_isLoading)
                              const LinearProgressIndicator(minHeight: 2),
                          ],
                        ),
                      ),
                    ),
                  ),
                  if (_errorMessage != null)
                    Positioned.fill(
                      child: ColoredBox(
                        color: theme.colorScheme.surface.withValues(
                          alpha: 0.92,
                        ),
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.cloud_off_rounded,
                                  size: 48,
                                  color: theme.colorScheme.error,
                                ),
                                const SizedBox(height: 12),
                                const Text(
                                  'Gagal memuat halaman verifikasi',
                                  style: TextStyle(fontWeight: FontWeight.bold),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  _errorMessage!,
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: 12.5,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                FilledButton.icon(
                                  onPressed: _reload,
                                  icon: const Icon(
                                    Icons.refresh_rounded,
                                    size: 18,
                                  ),
                                  label: const Text('Coba Lagi'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    )
                  else
                    Positioned(
                      left: 12,
                      right: 12,
                      bottom: 12,
                      child: SafeArea(
                        top: false,
                        child: Material(
                          color: theme.colorScheme.surfaceContainerHigh
                              .withValues(alpha: 0.94),
                          borderRadius: BorderRadius.circular(14),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 10,
                            ),
                            child: Row(
                              children: [
                                SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: _challengeState == 'ok'
                                      ? const CircularProgressIndicator(
                                          strokeWidth: 2.2,
                                        )
                                      : const Icon(
                                          Icons.verified_user_outlined,
                                          size: 18,
                                        ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _challengeState == 'ok'
                                        ? 'Verifikasi berhasil, menunggu halaman stabil...'
                                        : 'Selesaikan verifikasi bila diminta. Halaman akan tertutup otomatis setelah lolos.',
                                    style: TextStyle(
                                      fontSize: 12.5,
                                      color: theme.colorScheme.onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
