import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:manga_app/core/network/doh_resolver.dart';
import 'package:manga_app/core/storage/local_storage.dart';
import 'package:manga_app/shared/widgets/cached_cover.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory tempDir;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = await Directory.systemTemp.createTemp('indosat_resilience_test_');
    await LocalStorage.init(tempDir.path);
    DohResolver.configure('cloudflare');
    CachedCover.clearHostProxyCache();
  });

  tearDown(() async {
    DohResolver.configure('cloudflare');
    CachedCover.clearHostProxyCache();
    await Hive.close().timeout(
      const Duration(seconds: 1),
      onTimeout: () => <void>[],
    );
    if (tempDir.existsSync()) {
      try {
        await tempDir.delete(recursive: true);
      } catch (_) {}
    }
  });

  test('DohResolver parses IPv4 A records, caches hits, and falls back to secondary DoH', () async {
    final requestedUris = <Uri>[];
    int calls = 0;

    final first = await DohResolver.resolveHost(
      'cdn.example.com',
      jsonFetcher: (uri) async {
        requestedUris.add(uri);
        calls++;
        if (uri.host == 'cloudflare-dns.com') {
          return null; // Simulate primary DoH timeout/failure
        }
        return '{"Status":0,"Answer":[{"name":"cdn.example.com","type":1,"TTL":120,"data":"104.21.10.5"},{"name":"cdn.example.com","type":28,"TTL":120,"data":"2606:4700::1"}]}';
      },
    );

    expect(first.map((e) => e.address), ['104.21.10.5']);
    expect(requestedUris.map((u) => u.host), [
      'cloudflare-dns.com',
      'dns.google',
    ]);
    expect(calls, 2);

    // Subsequent lookup hits in-memory TTL cache without calling jsonFetcher again
    final second = await DohResolver.resolveHost(
      'cdn.example.com',
      jsonFetcher: (uri) async {
        calls++;
        return null;
      },
    );
    expect(second.map((e) => e.address), ['104.21.10.5']);
    expect(calls, 2);

    // Disabled DoH bypasses resolution
    DohResolver.configure('none');
    expect(DohResolver.isEnabled, isFalse);
    final disabled = await DohResolver.resolveHost(
      'cdn.example.com',
      jsonFetcher: (_) async {
        calls++;
        return null;
      },
    );
    expect(disabled, isEmpty);
    expect(calls, 2);
  });

  test(
    'DohResolver briefly caches failures to avoid repeating doomed lookups',
    () async {
      var calls = 0;
      for (var attempt = 0; attempt < 2; attempt++) {
        expect(
          await DohResolver.resolveHost(
            'slow.example.com',
            jsonFetcher: (_) async {
              calls++;
              return null;
            },
          ),
          isEmpty,
        );
      }
      expect(
        calls,
        2,
      ); // Primary and fallback once; next attempt uses negative cache.
    },
  );

  test('DohResolver bypasses IP literals, localhost, and custom DoH host', () {
    expect(DohResolver.shouldBypassHost('1.1.1.1'), isTrue);
    expect(DohResolver.shouldBypassHost('localhost'), isTrue);
    expect(DohResolver.shouldBypassHost('cdn.kiryuu.to'), isFalse);

    DohResolver.configure('custom', customUrl: 'https://dns.nextdns.io/abc123');
    expect(DohResolver.shouldBypassHost('dns.nextdns.io'), isTrue);
    expect(DohResolver.shouldBypassHost('cdn.kiryuu.to'), isFalse);
  });

  test('CachedCover remembers blocked hosts and rewrites subsequent URLs immediately', () async {
    await LocalStorage.setImageProxy('default');
    const url1 = 'https://blocked-cdn.example.com/ch1/001.jpg';
    const url2 = 'https://blocked-cdn.example.com/ch1/002.jpg';
    const okUrl = 'https://healthy-cdn.example.com/001.jpg';

    expect(CachedCover.normalizeUrl(url1), url1);

    // Simulate blocked-cdn failing direct and succeeding via i0.wp.com
    CachedCover.rememberHostProxy(url1, 'wp');
    expect(
      CachedCover.normalizeUrl(url2),
      'https://i0.wp.com/blocked-cdn.example.com/ch1/002.jpg',
    );
    // Unrelated hosts remain direct
    expect(CachedCover.normalizeUrl(okUrl), okUrl);

    // Clearing cache on network change restores direct attempts
    CachedCover.clearHostProxyCache();
    expect(CachedCover.normalizeUrl(url2), url2);
  });
}
