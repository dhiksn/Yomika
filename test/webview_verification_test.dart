import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:manga_app/core/network/webview_verification_service.dart';

void main() {
  group('WebView verification request parsing', () {
    test('parses HTTP_VERIFICATION_REQUIRED platform error details', () {
      final error = PlatformException(
        code: 'HTTP_VERIFICATION_REQUIRED',
        message: 'HTTP 403 verification required for https://v7.luvyaa.co/x',
        details: {
          'url': 'https://v7.luvyaa.co/x',
          'statusCode': 403,
          'source': 'luvyaa',
          'sourceName': 'Luvyaa',
          'userAgent': 'Mozilla/5.0 (Windows NT 10.0) Chrome/124',
          'referer': 'https://v7.luvyaa.co/',
          'reason': 'http_403_verification',
        },
      );

      final request = WebViewVerificationRequest.tryParse(error);

      expect(request, isNotNull);
      expect(request!.url, 'https://v7.luvyaa.co/x');
      expect(request.statusCode, 403);
      expect(request.sourceId, 'luvyaa');
      expect(request.sourceName, 'Luvyaa');
      expect(request.referer, 'https://v7.luvyaa.co/');
    });

    test('ignores other platform errors and invalid details', () {
      expect(
        WebViewVerificationRequest.tryParse(
          PlatformException(code: 'HTTP_ERROR', details: {'url': 'x'}),
        ),
        isNull,
      );
      expect(
        WebViewVerificationRequest.tryParse(
          PlatformException(code: 'HTTP_VERIFICATION_REQUIRED', details: null),
        ),
        isNull,
      );
    });
  });

  group('Verification User-Agent alignment', () {
    const engineUa =
        'Mozilla/5.0 (Linux; Android 14; Pixel 7) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Mobile Safari/537.36';
    const desktopUa =
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
        '(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36';

    test('aligns desktop parser UA with Android WebView engine UA', () {
      expect(
        WebViewVerificationService.chooseVerificationUserAgent(
          requestedUserAgent: desktopUa,
          engineUserAgent: engineUa,
        ),
        engineUa,
      );
    });

    test('keeps Android-compatible requested UA', () {
      const androidUa =
          'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/124 Mobile';
      expect(
        WebViewVerificationService.chooseVerificationUserAgent(
          requestedUserAgent: androidUa,
          engineUserAgent: engineUa,
        ),
        androidUa,
      );
    });

    test('falls back to engine UA when requested UA is missing', () {
      expect(
        WebViewVerificationService.chooseVerificationUserAgent(
          requestedUserAgent: null,
          engineUserAgent: engineUa,
        ),
        engineUa,
      );
    });
  });
}
