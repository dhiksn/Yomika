import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AppVersionInfo {
  final String versionName;
  final int versionCode;

  const AppVersionInfo({
    required this.versionName,
    required this.versionCode,
  });

  String get displayLabel => 'v$versionName';
}

class AppUpdateInfo {
  final String tagName;
  final String version;
  final String releaseNotes;
  final String htmlUrl;
  final String apkName;
  final String apkDownloadUrl;
  final int apkSizeBytes;
  final String currentVersion;

  const AppUpdateInfo({
    required this.tagName,
    required this.version,
    required this.releaseNotes,
    required this.htmlUrl,
    required this.apkName,
    required this.apkDownloadUrl,
    required this.apkSizeBytes,
    required this.currentVersion,
  });
}

enum AppUpdateStatus {
  updateAvailable,
  upToDate,
  noRelease,
  noApkAsset,
  error,
}

class AppUpdateCheckResult {
  final AppUpdateStatus status;
  final AppVersionInfo currentVersion;
  final AppUpdateInfo? updateInfo;
  final String? errorMessage;

  const AppUpdateCheckResult({
    required this.status,
    required this.currentVersion,
    this.updateInfo,
    this.errorMessage,
  });
}

class AppUpdateService {
  /// Test hooks; when null the real download/install path is used.
  @visibleForTesting
  static Future<String> Function(
    String url,
    String fileName, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  })? debugDownloadApkOverride;
  @visibleForTesting
  static Future<String> Function(String filePath)? debugInstallApkOverride;

  static const String repoOwner = 'dhiksn';
  static const String repoName = 'Yomika';
  static const String repoUrl = 'https://github.com/$repoOwner/$repoName';
  static const String latestReleaseApiUrl =
      'https://api.github.com/repos/$repoOwner/$repoName/releases/latest';

  static const MethodChannel _deviceChannel =
      MethodChannel('org.dhiksn.yomika/device');

  static final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 15),
      receiveTimeout: const Duration(seconds: 30),
      headers: const {
        'Accept': 'application/vnd.github+json',
        'X-GitHub-Api-Version': '2022-11-28',
        'User-Agent': 'Yomika-Android-Updater',
      },
    ),
  );

  static Future<AppVersionInfo> getCurrentVersion() async {
    try {
      final result = await _deviceChannel.invokeMethod<dynamic>('getAppVersion');
      if (result is Map) {
        final name = (result['versionName']?.toString() ?? '').trim();
        final codeRaw = result['versionCode'];
        final code = codeRaw is int
            ? codeRaw
            : (codeRaw is num ? codeRaw.toInt() : int.tryParse('$codeRaw') ?? 0);
        if (name.isNotEmpty) {
          return AppVersionInfo(versionName: name, versionCode: code);
        }
      }
    } catch (_) {
      // Fallback if called on non-Android or channel unavailable.
    }
    return const AppVersionInfo(versionName: '1.0.0', versionCode: 1);
  }

  static Future<List<String>> getSupportedAbis() async {
    try {
      final result =
          await _deviceChannel.invokeMethod<List<dynamic>>('getSupportedAbis');
      if (result != null) {
        return result.map((e) => e.toString().toLowerCase()).toList();
      }
    } catch (_) {}
    return const [];
  }

  /// Strips leading 'v'/'V' and optional build metadata '+...' / pre-release '-...'.
  static String normalizeVersion(String raw) {
    var v = raw.trim();
    if (v.startsWith('v') || v.startsWith('V')) {
      v = v.substring(1);
    }
    final plusIdx = v.indexOf('+');
    if (plusIdx != -1) {
      v = v.substring(0, plusIdx);
    }
    final dashIdx = v.indexOf('-');
    if (dashIdx != -1) {
      v = v.substring(0, dashIdx);
    }
    return v.trim();
  }

  /// Returns >0 if [a] > [b], <0 if [a] < [b], 0 if equal.
  static int compareVersions(String a, String b) {
    final normA = normalizeVersion(a);
    final normB = normalizeVersion(b);
    final partsA = normA.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final partsB = normB.split('.').map((p) => int.tryParse(p) ?? 0).toList();
    final maxLen =
        partsA.length > partsB.length ? partsA.length : partsB.length;
    for (var i = 0; i < maxLen; i++) {
      final valA = i < partsA.length ? partsA[i] : 0;
      final valB = i < partsB.length ? partsB[i] : 0;
      if (valA != valB) return valA.compareTo(valB);
    }
    return 0;
  }

  static Map<String, dynamic>? _pickBestApkAsset(
    List<dynamic> assets,
    List<String> supportedAbis,
  ) {
    final apkAssets = <Map<String, dynamic>>[];
    for (final item in assets) {
      if (item is Map) {
        final map = Map<String, dynamic>.from(item);
        final name = (map['name']?.toString() ?? '').toLowerCase();
        final url = (map['browser_download_url']?.toString() ?? '').trim();
        if (name.endsWith('.apk') && url.isNotEmpty) {
          apkAssets.add(map);
        }
      }
    }
    if (apkAssets.isEmpty) return null;

    // 1. Prefer exact ABI match following device preference order.
    for (final abi in supportedAbis) {
      for (final asset in apkAssets) {
        final name = (asset['name']?.toString() ?? '').toLowerCase();
        if (name.contains(abi)) {
          return asset;
        }
      }
    }

    // 2. Prefer universal / generic apk.
    for (final asset in apkAssets) {
      final name = (asset['name']?.toString() ?? '').toLowerCase();
      if (name.contains('universal')) {
        return asset;
      }
    }

    // 3. Fallback to first APK asset.
    return apkAssets.first;
  }

  static Future<AppUpdateCheckResult> checkForUpdate() async {
    final currentVersion = await getCurrentVersion();
    try {
      final response = await _dio.get<dynamic>(latestReleaseApiUrl);
      final data = response.data;
      if (data is! Map) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.error,
          currentVersion: currentVersion,
          errorMessage: 'Respons server GitHub tidak valid.',
        );
      }

      final tagName = (data['tag_name']?.toString() ?? '').trim();
      final latestVersion = normalizeVersion(tagName);
      final releaseNotes = (data['body']?.toString() ?? '').trim();
      final htmlUrl = (data['html_url']?.toString() ?? repoUrl).trim();
      final assets = data['assets'];

      if (latestVersion.isEmpty) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.noRelease,
          currentVersion: currentVersion,
        );
      }

      final cmp = compareVersions(latestVersion, currentVersion.versionName);
      if (cmp <= 0) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.upToDate,
          currentVersion: currentVersion,
        );
      }

      final abis = await getSupportedAbis();
      final asset = assets is List ? _pickBestApkAsset(assets, abis) : null;
      if (asset == null) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.noApkAsset,
          currentVersion: currentVersion,
          errorMessage:
              'Versi $latestVersion tersedia, tetapi tidak ada file APK pada rilis GitHub.',
        );
      }

      final apkName = (asset['name']?.toString() ?? 'yomika-update.apk').trim();
      final apkUrl = (asset['browser_download_url']?.toString() ?? '').trim();
      final sizeRaw = asset['size'];
      final apkSize = sizeRaw is int
          ? sizeRaw
          : (sizeRaw is num ? sizeRaw.toInt() : int.tryParse('$sizeRaw') ?? 0);

      return AppUpdateCheckResult(
        status: AppUpdateStatus.updateAvailable,
        currentVersion: currentVersion,
        updateInfo: AppUpdateInfo(
          tagName: tagName,
          version: latestVersion,
          releaseNotes: releaseNotes,
          htmlUrl: htmlUrl,
          apkName: apkName,
          apkDownloadUrl: apkUrl,
          apkSizeBytes: apkSize,
          currentVersion: currentVersion.versionName,
        ),
      );
    } on DioException catch (e) {
      if (e.response?.statusCode == 404) {
        return AppUpdateCheckResult(
          status: AppUpdateStatus.noRelease,
          currentVersion: currentVersion,
        );
      }
      final msg = e.type == DioExceptionType.connectionTimeout ||
              e.type == DioExceptionType.receiveTimeout
          ? 'Koneksi ke GitHub habis waktu.'
          : 'Gagal terhubung ke GitHub (${e.response?.statusCode ?? 'offline'}).';
      return AppUpdateCheckResult(
        status: AppUpdateStatus.error,
        currentVersion: currentVersion,
        errorMessage: msg,
      );
    } catch (e) {
      return AppUpdateCheckResult(
        status: AppUpdateStatus.error,
        currentVersion: currentVersion,
        errorMessage: 'Gagal memeriksa pembaruan: $e',
      );
    }
  }

  static Future<String> downloadApk(
    String url,
    String fileName, {
    void Function(int received, int total)? onProgress,
    CancelToken? cancelToken,
  }) async {
    final override = debugDownloadApkOverride;
    if (override != null) {
      return override(
        url,
        fileName,
        onProgress: onProgress,
        cancelToken: cancelToken,
      );
    }
    final extDirs = Platform.isAndroid
        ? await getExternalCacheDirectories()
        : null;
    final baseDir = (extDirs != null && extDirs.isNotEmpty)
        ? extDirs.first
        : await getTemporaryDirectory();
    final updatesDir = Directory('${baseDir.path}/updates');
    if (!await updatesDir.exists()) {
      await updatesDir.create(recursive: true);
    } else {
      // Remove older cached APK files to avoid wasting storage.
      try {
        await for (final entity in updatesDir.list()) {
          if (entity is File && entity.path.toLowerCase().endsWith('.apk')) {
            await entity.delete();
          }
        }
      } catch (_) {}
    }

    final safeName = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9._-]'), '_');
    final savePath = '${updatesDir.path}/$safeName';

    final downloadDio = Dio(
      BaseOptions(
        connectTimeout: const Duration(seconds: 20),
        receiveTimeout: const Duration(minutes: 10),
        followRedirects: true,
        headers: const {'User-Agent': 'Yomika-Android-Updater'},
      ),
    );

    await downloadDio.download(
      url,
      savePath,
      cancelToken: cancelToken,
      onReceiveProgress: onProgress,
    );
    return savePath;
  }

  /// Returns `'STARTED'`, `'PERMISSION_REQUIRED'`, or throws a [PlatformException].
  static Future<String> installApk(String filePath) async {
    final override = debugInstallApkOverride;
    if (override != null) {
      return override(filePath);
    }
    final result = await _deviceChannel.invokeMethod<String>(
      'installApk',
      {'filePath': filePath},
    );
    return result ?? 'ERROR';
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    const mb = 1024 * 1024;
    const kb = 1024;
    if (bytes >= mb) {
      return '${(bytes / mb).toStringAsFixed(1)} MB';
    }
    if (bytes >= kb) {
      return '${(bytes / kb).toStringAsFixed(0)} KB';
    }
    return '$bytes B';
  }
}
