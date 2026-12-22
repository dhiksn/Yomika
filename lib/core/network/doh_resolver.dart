import 'dart:async';
import 'dart:convert';
import 'dart:io';

class _DohCacheEntry {
  final List<InternetAddress> addresses;
  final DateTime expiresAt;

  const _DohCacheEntry(this.addresses, this.expiresAt);

  bool get isExpired => DateTime.now().isAfter(expiresAt);
}

class _DirectHttpOverrides extends HttpOverrides {}

/// Lightweight DNS-over-HTTPS (DoH) IPv4 resolver for Dart [HttpClient].
///
/// Uses provider hostnames for valid TLS/SNI, with trusted bootstrap IPs to avoid
/// requiring system DNS to resolve the DoH endpoint itself.
class DohResolver {
  static const _requestTimeout = Duration(seconds: 2);
  static String _provider = 'cloudflare';
  static String _customUrl = '';
  static String? _customHost;

  static final Map<String, _DohCacheEntry> _cache = {};
  static final Map<String, Future<List<InternetAddress>>> _inFlight = {};

  static HttpClient? _client;

  static HttpClient get _rawClient =>
      _client ??= HttpOverrides.runZoned<HttpClient>(
        () {
          final client = HttpClient()
            ..connectionTimeout = _requestTimeout
            ..idleTimeout = const Duration(seconds: 10);
          client.connectionFactory = (uri, proxyHost, proxyPort) async {
            final port = uri.port > 0 ? uri.port : 443;
            final task = proxyHost != null && proxyPort != null
                ? await Socket.startConnect(proxyHost, proxyPort)
                : await Socket.startConnect(
                    _bootstrapAddress(uri) ?? uri.host,
                    port,
                  );
            if (uri.scheme != 'https' || proxyHost != null) return task;
            return ConnectionTask.fromSocket(
              task.socket.then(
                (socket) => SecureSocket.secure(socket, host: uri.host),
              ),
              task.cancel,
            );
          };
          return client;
        },
        createHttpClient: (_) => _DirectHttpOverrides().createHttpClient(null),
      );

  static String get provider => _provider;

  static bool get isEnabled => _provider != 'none';

  /// Configures the active DoH provider and clears stale DNS cache entries.
  static void configure(String provider, {String? customUrl}) {
    final normalized = provider.trim().toLowerCase();
    _provider = normalized.isEmpty ? 'cloudflare' : normalized;
    _customUrl = (customUrl ?? '').trim();
    _customHost = _customUrl.isNotEmpty
        ? Uri.tryParse(_customUrl)?.host.toLowerCase()
        : null;
    clearCache();
  }

  static void clearCache() {
    _cache.clear();
    _inFlight.clear();
  }

  /// Returns `true` if [host] should bypass DoH resolution (IP literals,
  /// localhost, or the configured custom DoH server hostname itself).
  static bool shouldBypassHost(String host) {
    final clean = host.trim().toLowerCase();
    if (clean.isEmpty || clean == 'localhost') return true;
    if (InternetAddress.tryParse(clean) != null) return true;
    if (_customHost != null && _customHost == clean) return true;
    return false;
  }

  /// Bootstrap IPs avoid ISP DNS for DoH itself while preserving hostname SNI
  /// and certificate validation. Unknown/custom endpoints use system DNS.
  static String? _bootstrapAddress(Uri uri) => switch (uri.host.toLowerCase()) {
    'cloudflare-dns.com' => '1.1.1.1',
    'dns.google' => '8.8.8.8',
    'dns.adguard-dns.com' => '94.140.14.14',
    'dns.quad9.net' => '9.9.9.9',
    _ => null,
  };

  /// Resolves [host] to IPv4 addresses via the configured DoH provider.
  /// Returns an empty list if DoH is disabled or all DoH attempts fail so the
  /// caller can gracefully fall back to system DNS.
  static Future<List<InternetAddress>> resolveHost(
    String host, {
    Future<String?> Function(Uri uri)? jsonFetcher,
  }) async {
    if (!isEnabled || shouldBypassHost(host)) return const [];

    final key = host.trim().toLowerCase();
    final cached = _cache[key];
    if (cached != null && !cached.isExpired) {
      return cached.addresses;
    }

    final existing = _inFlight[key];
    if (existing != null) return existing;

    final future = _resolveHostInternal(key, jsonFetcher: jsonFetcher);
    _inFlight[key] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(key);
    }
  }

  static Future<List<InternetAddress>> _resolveHostInternal(
    String host, {
    Future<String?> Function(Uri uri)? jsonFetcher,
  }) async {
    final endpoints = _endpointsFor(host);
    for (final uri in endpoints) {
      try {
        final body = await (jsonFetcher != null
            ? jsonFetcher(uri)
            : _fetchJson(uri));
        if (body == null || body.isEmpty) continue;
        final parsed = parseDnsJsonResponse(body);
        if (parsed.addresses.isNotEmpty) {
          _cache[host] = _DohCacheEntry(
            parsed.addresses,
            DateTime.now().add(Duration(seconds: parsed.ttlSeconds)),
          );
          return parsed.addresses;
        }
      } catch (_) {}
    }
    // ponytail: short negative cache; prevents every image from re-querying a
    // broken DoH path while preserving quick recovery after network changes.
    _cache[host] = _DohCacheEntry(
      const [],
      DateTime.now().add(const Duration(seconds: 15)),
    );
    return const [];
  }

  static List<Uri> _endpointsFor(String host) {
    final encoded = Uri.encodeQueryComponent(host);
    switch (_provider) {
      case 'google':
        return [
          Uri.parse('https://dns.google/resolve?name=$encoded&type=A'),
          Uri.parse(
            'https://cloudflare-dns.com/dns-query?name=$encoded&type=A',
          ),
        ];
      case 'adguard':
        return [
          Uri.parse(
            'https://dns.adguard-dns.com/dns-query?name=$encoded&type=A',
          ),
          Uri.parse(
            'https://cloudflare-dns.com/dns-query?name=$encoded&type=A',
          ),
        ];
      case 'quad9':
        return [
          Uri.parse('https://dns.quad9.net/dns-query?name=$encoded&type=A'),
          Uri.parse(
            'https://cloudflare-dns.com/dns-query?name=$encoded&type=A',
          ),
        ];
      case 'custom':
        if (_customUrl.isNotEmpty) {
          final sep = _customUrl.contains('?') ? '&' : '?';
          return [Uri.parse('$_customUrl${sep}name=$encoded&type=A')];
        }
        return [
          Uri.parse(
            'https://cloudflare-dns.com/dns-query?name=$encoded&type=A',
          ),
        ];
      case 'cloudflare':
      default:
        return [
          Uri.parse(
            'https://cloudflare-dns.com/dns-query?name=$encoded&type=A',
          ),
          Uri.parse('https://dns.google/resolve?name=$encoded&type=A'),
        ];
    }
  }

  static Future<String?> _fetchJson(Uri uri) async {
    final req = await _rawClient.getUrl(uri).timeout(_requestTimeout);
    req.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
    final resp = await req.close().timeout(_requestTimeout);
    if (resp.statusCode != HttpStatus.ok) {
      await resp.drain<void>();
      return null;
    }
    return resp.transform(utf8.decoder).join().timeout(_requestTimeout);
  }

  /// Parses an RFC 8484 / DNS-JSON response body into IPv4 [InternetAddress]es
  /// and a clamped cache TTL in seconds (`60..600`).
  static ({List<InternetAddress> addresses, int ttlSeconds})
  parseDnsJsonResponse(String body) {
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      return (addresses: const [], ttlSeconds: 60);
    }
    final status = (decoded['Status'] as num?)?.toInt() ?? 0;
    if (status != 0) {
      return (addresses: const [], ttlSeconds: 60);
    }
    final answers = decoded['Answer'];
    if (answers is! List) {
      return (addresses: const [], ttlSeconds: 60);
    }

    final addresses = <InternetAddress>[];
    int minTtl = 300;
    for (final entry in answers) {
      if (entry is! Map) continue;
      final type = (entry['type'] as num?)?.toInt();
      if (type != 1) continue; // IPv4 A record only
      final data = entry['data']?.toString().trim() ?? '';
      final addr = InternetAddress.tryParse(data);
      if (addr == null || addr.type != InternetAddressType.IPv4) continue;
      addresses.add(addr);
      final ttl = (entry['TTL'] as num?)?.toInt();
      if (ttl != null && ttl > 0 && ttl < minTtl) {
        minTtl = ttl;
      }
    }

    return (addresses: addresses, ttlSeconds: minTtl.clamp(60, 600));
  }
}
