import 'dart:io';
import '../storage/local_storage.dart';
import 'doh_resolver.dart';

/// Global HttpOverrides that dynamically applies user-configured network preferences:
/// - Bad certificate acceptance (SSL bypass)
/// - Manual HTTP / SOCKS proxy routing
/// - DNS-over-HTTPS (DoH) IPv4 resolution & bounded cellular connection timeouts
class AppHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    final client = super.createHttpClient(context);
    client.connectionTimeout = const Duration(seconds: 10);
    client.idleTimeout = const Duration(seconds: 15);
    client.maxConnectionsPerHost = 6;

    // Apply SSL bypass if enabled in settings
    final sslBypass = LocalStorage.isSslBypassEnabled();
    if (sslBypass) {
      client.badCertificateCallback = (X509Certificate cert, String host, int port) => true;
    }

    // Apply manual proxy if enabled in settings
    if (LocalStorage.isManualProxyEnabled()) {
      final host = LocalStorage.getManualProxyHost().trim();
      final port = LocalStorage.getManualProxyPort();
      final type = LocalStorage.getManualProxyType().toUpperCase();
      if (host.isNotEmpty) {
        if (type.contains('SOCKS')) {
          client.findProxy = (uri) => 'SOCKS $host:$port;';
        } else {
          client.findProxy = (uri) => 'PROXY $host:$port;';
        }
        return client;
      }
    }

    // Route direct domain connections through DoH IPv4 resolution so mobile
    // ISP DNS blocking/poisoning and slow IPv6 routes don't stall loads.
    // Note: dart:io HttpClient expects connectionFactory to return an already-secured
    // SecureSocket for https:// URIs.
    client.connectionFactory = (Uri uri, String? proxyHost, int? proxyPort) async {
      if (proxyHost != null && proxyPort != null) {
        return Socket.startConnect(proxyHost, proxyPort);
      }
      final port = uri.port > 0 ? uri.port : (uri.scheme == 'https' ? 443 : 80);
      Object target = uri.host;
      if (DohResolver.isEnabled && !DohResolver.shouldBypassHost(uri.host)) {
        final resolved = await DohResolver.resolveHost(uri.host);
        if (resolved.isNotEmpty) {
          target = resolved.first;
        }
      }
      final task = await Socket.startConnect(target, port);
      if (uri.scheme == 'https') {
        return ConnectionTask.fromSocket(
          task.socket.then(
            (socket) => SecureSocket.secure(
              socket,
              host: uri.host,
              onBadCertificate: sslBypass ? (_) => true : null,
            ),
          ),
          task.cancel,
        );
      }
      return task;
    };

    return client;
  }

  /// Installs or updates the global HttpOverrides.
  static void install() {
    HttpOverrides.global = AppHttpOverrides();
  }
}
