class DockerContainerInfo {
  const DockerContainerInfo({
    required this.id,
    required this.name,
    required this.image,
    required this.state,
    required this.status,
    required this.ports,
  });

  final String id;
  final String name;
  final String image;
  final String state;
  final String status;
  final String ports;

  bool get isRunning => state.toLowerCase() == 'running';
}

class SystemServiceInfo {
  const SystemServiceInfo({
    required this.name,
    required this.activeState,
    required this.subState,
    this.description = '',
  });

  final String name;
  final String activeState;
  final String subState;
  final String description;

  bool get isActive => activeState.toLowerCase() == 'active';
  bool get isFailed => activeState.toLowerCase() == 'failed';
}

class ParsedSshQuickInput {
  const ParsedSshQuickInput({
    required this.host,
    this.port = 22,
    this.username = 'root',
    this.identityFilePath,
  });

  final String host;
  final int port;
  final String username;
  final String? identityFilePath;

  /// Parses quick inputs like:
  /// - `ssh -p 2222 root@1.2.3.4 -i ~/.ssh/id_ed25519`
  /// - `ubuntu@example.com:2200`
  /// - `1.2.3.4`
  static ParsedSshQuickInput? tryParse(String raw) {
    final text = raw.trim();
    if (text.isEmpty) return null;

    final tokens = text.split(RegExp(r'\s+'));
    var port = 22;
    String? identity;
    String? target;

    for (var i = 0; i < tokens.length; i++) {
      final t = tokens[i];
      if (t == 'ssh') continue;
      if (t == '-p' && i + 1 < tokens.length) {
        port = int.tryParse(tokens[++i]) ?? port;
      } else if (t == '-i' && i + 1 < tokens.length) {
        identity = tokens[++i];
      } else if (t.startsWith('-')) {
        continue;
      } else {
        target = t;
      }
    }

    if (target == null || target.isEmpty) return null;

    var user = 'root';
    var hostPart = target;
    if (hostPart.contains('@')) {
      final split = hostPart.split('@');
      if (split.first.isNotEmpty) user = split.first;
      hostPart = split.sublist(1).join('@');
    }

    if (hostPart.contains(':') && !hostPart.contains('[')) {
      final idx = hostPart.lastIndexOf(':');
      final parsedPort = int.tryParse(hostPart.substring(idx + 1));
      if (parsedPort != null) {
        port = parsedPort;
        hostPart = hostPart.substring(0, idx);
      }
    }

    if (hostPart.isEmpty) return null;
    return ParsedSshQuickInput(
      host: hostPart,
      port: port,
      username: user,
      identityFilePath: identity,
    );
  }
}
