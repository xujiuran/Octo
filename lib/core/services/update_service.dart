import 'dart:convert';
import 'dart:io';

class ReleaseAssetInfo {
  const ReleaseAssetInfo({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
}

class ReleaseInfo {
  const ReleaseInfo({
    required this.version,
    required this.tagName,
    required this.htmlUrl,
    required this.notes,
    this.matchedAsset,
  });

  final String version;
  final String tagName;
  final String htmlUrl;
  final String notes;
  final ReleaseAssetInfo? matchedAsset;
}

class UpdateCheckResult {
  const UpdateCheckResult({
    required this.hasUpdate,
    required this.currentVersion,
    this.latest,
    this.error,
  });

  final bool hasUpdate;
  final String currentVersion;
  final ReleaseInfo? latest;
  final String? error;
}

class UpdateService {
  /// Keep in sync with pubspec.yaml `version`.
  static const String currentVersion = '1.0.1';

  /// Compares two semantic version strings (e.g. `v1.2.0` vs `1.1.9`).
  static bool isNewerVersion(String latestRaw, String currentRaw) {
    List<int> parse(String raw) {
      final clean = raw.trim().replaceFirst(RegExp(r'^[vV]'), '').split('+').first.split('-').first;
      return clean
          .split('.')
          .map((e) => int.tryParse(e.trim()) ?? 0)
          .toList();
    }

    final latest = parse(latestRaw);
    final current = parse(currentRaw);
    final maxLen = latest.length > current.length ? latest.length : current.length;

    for (var i = 0; i < maxLen; i++) {
      final l = i < latest.length ? latest[i] : 0;
      final c = i < current.length ? current[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  /// Fetches the latest GitHub release for `owner/repo`.
  static Future<UpdateCheckResult> checkForUpdates(String repo) async {
    final trimmed = repo.trim();
    if (!RegExp(r'^[^/\s]+/[^/\s]+$').hasMatch(trimmed)) {
      return const UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVersion,
        error: '仓库格式应为 owner/repo（例如 xujiuran/vps-pilot）',
      );
    }

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final uri = Uri.https('api.github.com', '/repos/$trimmed/releases/latest');
      final req = await client.getUrl(uri);
      req.headers.set(HttpHeaders.userAgentHeader, 'VPS-Pilot/$currentVersion');
      req.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');

      final resp = await req.close().timeout(const Duration(seconds: 12));
      final body = await resp.transform(utf8.decoder).join();

      if (resp.statusCode == 404) {
        return const UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVersion,
          error: '未找到已发布的 Release（请确认仓库为公开且已推送 v* 标签）',
        );
      }
      if (resp.statusCode != 200) {
        return UpdateCheckResult(
          hasUpdate: false,
          currentVersion: currentVersion,
          error: 'GitHub API 返回 HTTP ${resp.statusCode}',
        );
      }

      final json = jsonDecode(body) as Map<String, dynamic>;
      final tagName = (json['tag_name'] as String? ?? '').trim();
      final version = tagName.replaceFirst(RegExp(r'^[vV]'), '');
      final htmlUrl = json['html_url'] as String? ?? 'https://github.com/$trimmed/releases';
      final notes = (json['body'] as String? ?? '').trim();

      final assets = (json['assets'] as List<dynamic>? ?? const [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .map(
            (m) => ReleaseAssetInfo(
              name: m['name'] as String? ?? '',
              downloadUrl: m['browser_download_url'] as String? ?? '',
              sizeBytes: (m['size'] as num?)?.toInt() ?? 0,
            ),
          )
          .toList();

      final matched = _matchAssetForCurrentPlatform(assets);
      final latest = ReleaseInfo(
        version: version.isEmpty ? tagName : version,
        tagName: tagName,
        htmlUrl: htmlUrl,
        notes: notes.isEmpty ? '暂无更新说明' : notes,
        matchedAsset: matched,
      );

      return UpdateCheckResult(
        hasUpdate: isNewerVersion(latest.version, currentVersion),
        currentVersion: currentVersion,
        latest: latest,
      );
    } catch (e) {
      return UpdateCheckResult(
        hasUpdate: false,
        currentVersion: currentVersion,
        error: '检查更新失败：$e',
      );
    } finally {
      client.close(force: true);
    }
  }

  static ReleaseAssetInfo? _matchAssetForCurrentPlatform(
    List<ReleaseAssetInfo> assets,
  ) {
    if (assets.isEmpty) return null;
    if (Platform.isMacOS) {
      return assets.where((a) => a.name.toLowerCase().endsWith('.dmg')).firstOrNull;
    }
    if (Platform.isWindows) {
      return assets
              .where((a) => a.name.toLowerCase().endsWith('.exe'))
              .firstOrNull ??
          assets
              .where((a) =>
                  a.name.toLowerCase().contains('windows') &&
                  a.name.toLowerCase().endsWith('.zip'))
              .firstOrNull;
    }
    if (Platform.isAndroid) {
      return assets.where((a) => a.name.toLowerCase().endsWith('.apk')).firstOrNull;
    }
    return null;
  }

  /// Downloads a release asset into the user's Downloads folder (or temp dir)
  /// and reports progress in `[0.0, 1.0]`.
  static Future<String> downloadAsset(
    ReleaseAssetInfo asset, {
    void Function(double progress)? onProgress,
  }) async {
    final targetDir = _resolveDownloadDir();
    final sep = Platform.isWindows ? '\\' : '/';
    final outPath = '$targetDir$sep${asset.name}';

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(asset.downloadUrl));
      req.headers.set(HttpHeaders.userAgentHeader, 'VPS-Pilot/$currentVersion');
      final resp = await req.close();
      if (resp.statusCode != 200) {
        throw HttpException('下载失败：HTTP ${resp.statusCode}');
      }

      final total = resp.contentLength > 0 ? resp.contentLength : asset.sizeBytes;
      var received = 0;
      final file = File(outPath);
      final sink = file.openWrite();

      await for (final chunk in resp) {
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) {
          onProgress?.call((received / total).clamp(0.0, 1.0));
        }
      }
      await sink.close();
      onProgress?.call(1.0);
      return outPath;
    } finally {
      client.close(force: true);
    }
  }

  static String _resolveDownloadDir() {
    if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && Directory('$home/Downloads').existsSync()) {
        return '$home/Downloads';
      }
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null && Directory('$home\\Downloads').existsSync()) {
        return '$home\\Downloads';
      }
    }
    return Directory.systemTemp.path;
  }

  /// Opens a local downloaded installer or an external URL using OS handlers.
  static Future<void> openPathOrUrl(String target) async {
    if (Platform.isMacOS) {
      await Process.run('open', [target]);
    } else if (Platform.isWindows) {
      await Process.run('cmd', ['/c', 'start', '', target]);
    } else if (Platform.isLinux) {
      await Process.run('xdg-open', [target]);
    }
  }
}
