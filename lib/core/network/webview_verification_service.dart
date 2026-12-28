import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/webview/webview_verification_screen.dart';
import '../navigation/root_navigator.dart';

class WebViewVerificationRequest {
  final String url;
  final int statusCode;
  final String? sourceId;
  final String? sourceName;
  final String? userAgent;
  final String? referer;
  final String? reason;

  const WebViewVerificationRequest({
    required this.url,
    required this.statusCode,
    this.sourceId,
    this.sourceName,
    this.userAgent,
    this.referer,
    this.reason,
  });

  static WebViewVerificationRequest? tryParse(PlatformException error) {
    if (error.code != 'HTTP_VERIFICATION_REQUIRED') return null;
    final raw = error.details;
    if (raw is! Map) return null;
    final url = raw['url']?.toString().trim() ?? '';
    if (url.isEmpty) return null;
    return WebViewVerificationRequest(
      url: url,
      statusCode: (raw['statusCode'] as num?)?.toInt() ?? 403,
      sourceId: raw['source']?.toString(),
      sourceName: raw['sourceName']?.toString(),
      userAgent: raw['userAgent']?.toString(),
      referer: raw['referer']?.toString(),
      reason: raw['reason']?.toString(),
    );
  }
}

/// Matches the cookie/User-Agent/retry behaviour from Kotatsu-Redo:
/// - one verification WebView session per host at a time;
/// - short success cooldown, longer failure cooldown (prevents verification loops);
/// - the WebView's User-Agent is aligned with the Android engine when a parser
///   uses a desktop UA that would contradict the WebView/Turnstile fingerprint;
/// - cookies stay in Android WebView's CookieManager, shared with OkHttp.
class WebViewVerificationService {
  WebViewVerificationService._();

  static const MethodChannel _channel = MethodChannel('org.dhiksn.yomika/manga');
  static const Duration _recentSuccessCooldown = Duration(seconds: 30);
  static const Duration _recentFailureCooldown = Duration(minutes: 3);

  static final Map<String, DateTime> _recentSuccessAt = {};
  static final Map<String, DateTime> _recentFailureAt = {};
  static final Map<String, Future<bool>> _inFlight = {};

  static String _hostOf(String url) {
    final host = Uri.tryParse(url)?.host.trim().toLowerCase() ?? '';
    return host.isNotEmpty ? host : url.trim().toLowerCase();
  }

  static Future<bool> verify(WebViewVerificationRequest request) async {
    final host = _hostOf(request.url);
    final now = DateTime.now();

    final lastSuccess = _recentSuccessAt[host];
    if (lastSuccess != null &&
        now.difference(lastSuccess) < _recentSuccessCooldown) {
      return true;
    }
    final lastFailure = _recentFailureAt[host];
    if (lastFailure != null &&
        now.difference(lastFailure) < _recentFailureCooldown) {
      return false;
    }

    final existing = _inFlight[host];
    if (existing != null) return existing;

    final future = _runVerification(request, host);
    _inFlight[host] = future;
    try {
      final success = await future;
      if (success) {
        _recentSuccessAt[host] = DateTime.now();
        _recentFailureAt.remove(host);
      } else {
        _recentFailureAt[host] = DateTime.now();
      }
      return success;
    } finally {
      if (identical(_inFlight[host], future)) {
        _inFlight.remove(host);
      }
    }
  }

  static Future<void> notifyVerificationIneffective(String url) async {
    final host = _hostOf(url);
    _recentSuccessAt.remove(host);
    _recentFailureAt[host] = DateTime.now();
  }

  static Future<bool> _runVerification(
    WebViewVerificationRequest request,
    String host,
  ) async {
    final navigator = rootNavigatorKey.currentState;
    final overlay = navigator?.overlay;
    if (overlay == null) return false;

    String? engineUserAgent;
    try {
      engineUserAgent = await _channel.invokeMethod<String>(
        'getDefaultUserAgent',
      );
    } catch (_) {}

    final userAgent = chooseVerificationUserAgent(
      requestedUserAgent: request.userAgent,
      engineUserAgent: engineUserAgent,
    );

    // Use an overlay instead of a modal route so the hidden auto-solve phase
    // does not put a modal barrier over the app (mirrors Kotatsu's hidden
    // notice: WebView stays rendered at alpha 0.01 while user touches pass through).
    final completer = Completer<bool>();
    late final OverlayEntry entry;
    entry = OverlayEntry(
      builder: (context) => WebViewVerificationScreen(
        url: request.url,
        sourceName: request.sourceName ?? request.sourceId ?? host,
        userAgent: userAgent.isEmpty ? null : userAgent,
        onFinished: (success) {
          if (!completer.isCompleted) completer.complete(success);
        },
      ),
    );
    overlay.insert(entry);
    bool verified = false;
    try {
      verified = await completer.future;
    } finally {
      if (entry.mounted) entry.remove();
    }
    if (!verified) return false;

    try {
      await _channel.invokeMethod<bool>('setVerifiedUserAgent', {
        'url': request.url,
        'userAgent': userAgent,
      });
    } catch (_) {}
    try {
      await _channel.invokeMethod<bool>('flushCookies');
    } catch (_) {}
    return true;
  }

  @visibleForTesting
  static String chooseVerificationUserAgent({
    String? requestedUserAgent,
    String? engineUserAgent,
  }) {
    final requested = requestedUserAgent?.trim() ?? '';
    final engine = engineUserAgent?.trim() ?? '';
    final engineLooksAndroid = engine.toLowerCase().contains('android');
    final requestedLooksAndroid = requested.toLowerCase().contains('android');

    // Same rationale as Kotatsu CloudFlareActivity.alignUserAgentWithEngine:
    // a desktop UA on an Android WebView contradicts navigator.userAgentData,
    // platform, touch points, and WebGL fingerprint and makes Turnstile fail.
    if (engineLooksAndroid &&
        requested.isNotEmpty &&
        !requestedLooksAndroid) {
      return engine;
    }
    if (requested.isNotEmpty) return requested;
    return engine;
  }
}
