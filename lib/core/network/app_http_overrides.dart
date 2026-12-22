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
      client.badCertificateCallback = (
        X509Certificate cert,
        String host,
        int port,
      ) => true;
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
      final targets = <Object>[];
      if (DohResolver.isEnabled && !DohResolver.shouldBypassHost(uri.host)) {
        final resolved = await DohResolver.resolveHost(uri.host);
        targets.addAll(resolved);
      }
      // ponytail: try DoH IPv4 first, then system DNS; add address racing only
      // if measured connection failures justify the extra networking logic.
      if (targets.isEmpty || targets.last != uri.host) targets.add(uri.host);
      Object? lastError;
      for (final target in targets) {
        ConnectionTask<Socket>? task;
        Socket? socket;
        try {
          task = await Socket.startConnect(target, port);
          socket = await task.socket.timeout(const Duration(seconds: 3));
          if (uri.scheme == 'https') {
            // Await TLS here: returning its pending future bypasses this loop's
            // fallback when a resolved address connects but stalls at handshake.
            final secureSocket = await SecureSocket.secure(
              socket,
              host: uri.host,
              onBadCertificate: sslBypass ? (_) => true : null,
            ).timeout(const Duration(seconds: 3));
            return ConnectionTask.fromSocket(
              Future.value(secureSocket),
              task.cancel,
            );
          }
          return ConnectionTask.fromSocket(Future.value(socket), task.cancel);
        } catch (error) {
          lastError = error;
          socket?.destroy();
          task?.cancel();
        }
      }
      throw lastError ?? SocketException('Unable to connect to ${uri.host}');
    };

    return client;
  }

  /// Installs or updates the global HttpOverrides.
  static void install() {
    HttpOverrides.global = AppHttpOverrides();
  }
}
