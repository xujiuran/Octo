import 'dart:convert';
import 'dart:io';

import 'package:uuid/uuid.dart';

import '../models/quick_command.dart';
import '../models/vps_host.dart';

class ImportedConfigBundle {
  const ImportedConfigBundle({
    required this.hosts,
    required this.commands,
  });

  final List<VpsHost> hosts;
  final List<QuickCommand> commands;
}

class SshConfigParser {
  static const _uuid = Uuid();

  static String _stripQuotes(String raw) {
    final s = raw.trim();
    if (s.length >= 2 &&
        ((s.startsWith('"') && s.endsWith('"')) ||
            (s.startsWith("'") && s.endsWith("'")))) {
      return s.substring(1, s.length - 1).trim();
    }
    return s;
  }

  /// Parses an OpenSSH config string (e.g. ~/.ssh/config) into [VpsHost] entries.
  static List<VpsHost> parseOpenSshConfig(String content) {
    final hosts = <VpsHost>[];
    String? currentAlias;
    String? hostName;
    int port = 22;
    String user = 'root';
    String? identityFile;

    void flush() {
      if (currentAlias == null) return;
      if (currentAlias!.contains('*') || currentAlias!.contains('?')) return;
      final resolvedHost = hostName ?? currentAlias!;
      hosts.add(
        VpsHost(
          id: _uuid.v4(),
          name: currentAlias!,
          host: resolvedHost,
          port: port,
          username: user,
          authType: SshAuthType.privateKey,
          group: 'SSH Config 导入',
          identityFilePath: identityFile,
        ),
      );
    }

    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.split('#').first.trim();
      if (line.isEmpty) continue;

      final parts = line.split(RegExp(r'\s+|='));
      if (parts.length < 2) continue;

      final key = parts.first.toLowerCase();
      final value = _stripQuotes(parts.sublist(1).join(' ').trim());

      switch (key) {
        case 'host':
          flush();
          currentAlias = value.split(RegExp(r'\s+')).first;
          hostName = null;
          port = 22;
          user = 'root';
          identityFile = null;
        case 'hostname':
          hostName = value;
        case 'port':
          port = int.tryParse(value) ?? 22;
        case 'user':
          user = value;
        case 'identityfile':
          identityFile = value;
      }
    }
    flush();
    return hosts;
  }

  /// Resolves the default ~/.ssh directory on desktop platforms (macOS/Windows/Linux).
  static String? defaultDesktopSshDir() {
    if (Platform.isMacOS || Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        return '$home/.ssh';
      }
    } else if (Platform.isWindows) {
      final home = Platform.environment['USERPROFILE'];
      if (home != null && home.isNotEmpty) {
        return '$home\\.ssh';
      }
    }
    return null;
  }

  /// Resolves the default ~/.ssh/config path on desktop platforms (macOS/Windows/Linux).
  static String? defaultDesktopSshConfigPath() {
    final dir = defaultDesktopSshDir();
    if (dir == null) return null;
    final sep = Platform.isWindows ? '\\' : '/';
    return '$dir${sep}config';
  }

  /// Finds the first default private key in ~/.ssh (id_ed25519 / id_rsa / id_ecdsa).
  static Future<String?> findDefaultPrivateKeyPath() async {
    final dir = defaultDesktopSshDir();
    if (dir == null) return null;
    final sep = Platform.isWindows ? '\\' : '/';
    for (final name in const ['id_ed25519', 'id_rsa', 'id_ecdsa']) {
      final candidate = '$dir$sep$name';
      if (await File(candidate).exists()) {
        return candidate;
      }
    }
    return null;
  }

  /// Parses non-hashed hosts from ~/.ssh/known_hosts as fallback discoveries.
  static List<VpsHost> parseKnownHosts(
    String content, {
    String? defaultKeyPath,
  }) {
    final seen = <String>{};
    final hosts = <VpsHost>[];
    for (final rawLine in const LineSplitter().convert(content)) {
      final line = rawLine.trim();
      if (line.isEmpty || line.startsWith('#') || line.startsWith('|1|')) {
        continue;
      }
      final firstCol = line.split(RegExp(r'\s+')).first;
      for (final token in firstCol.split(',')) {
        var host = token.trim();
        var port = 22;
        if (host.startsWith('[') && host.contains(']:')) {
          final idx = host.indexOf(']:');
          port = int.tryParse(host.substring(idx + 2)) ?? 22;
          host = host.substring(1, idx);
        }
        if (host.isEmpty || host.contains('*') || host.contains('?')) continue;
        final dedupKey = '$host:$port';
        if (seen.add(dedupKey)) {
          hosts.add(
            VpsHost(
              id: _uuid.v4(),
              name: host,
              host: host,
              port: port,
              username: 'root',
              authType: defaultKeyPath != null
                  ? SshAuthType.privateKey
                  : SshAuthType.password,
              group: 'known_hosts 发现',
              identityFilePath: defaultKeyPath,
            ),
          );
        }
      }
    }
    return hosts;
  }

  /// Exports hosts (without secrets) and custom commands to formatted JSON.
  static String exportBundleJson({
    required List<VpsHost> hosts,
    required List<QuickCommand> commands,
  }) {
    final payload = {
      'schema': 'vps-pilot/v1',
      'exportedAt': DateTime.now().toIso8601String(),
      'hosts': hosts.map((h) => h.toJson()).toList(),
      'commands': commands.map((c) => c.toJson()).toList(),
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Imports hosts and commands from a VPS Pilot JSON bundle.
  static ImportedConfigBundle importBundleJson(String rawJson) {
    final decoded = jsonDecode(rawJson) as Map<String, dynamic>;
    final hosts = (decoded['hosts'] as List<dynamic>? ?? const [])
        .map((e) => VpsHost.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    final commands = (decoded['commands'] as List<dynamic>? ?? const [])
        .map((e) => QuickCommand.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
    return ImportedConfigBundle(hosts: hosts, commands: commands);
  }
}
