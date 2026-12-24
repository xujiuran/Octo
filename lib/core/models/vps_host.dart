enum SshAuthType { password, privateKey }

class SshEndpoint {
  const SshEndpoint(this.host, this.port);

  final String host;
  final int port;

  String get label => '$host:$port';

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SshEndpoint && host == other.host && port == other.port;

  @override
  int get hashCode => Object.hash(host, port);

  @override
  String toString() => label;
}

class VpsHost {
  const VpsHost({
    required this.id,
    required this.name,
    required this.host,
    this.port = 22,
    this.username = 'root',
    this.authType = SshAuthType.privateKey,
    this.group = '默认分组',
    this.tags = const [],
    this.note = '',
    this.identityFilePath,
    this.fallbackPorts = const [],
    this.fallbackHost,
  });

  final String id;
  final String name;
  final String host;
  final int port;
  final String username;
  final SshAuthType authType;
  final String group;
  final List<String> tags;
  final String note;
  final String? identityFilePath;
  final List<int> fallbackPorts;
  final String? fallbackHost;

  String get addressLabel => '$username@$host:$port';

  /// Parses comma/space/semicolon-separated port numbers, keeping valid
  /// ports (1..65535) deduplicated in input order.
  static List<int> parsePortList(String raw) {
    final result = <int>[];
    final seen = <int>{};
    for (final token in raw.split(RegExp(r'[\s,;，；]+'))) {
      final t = token.trim();
      if (t.isEmpty) continue;
      final p = int.tryParse(t);
      if (p != null && p >= 1 && p <= 65535 && seen.add(p)) {
        result.add(p);
      }
    }
    return result;
  }

  /// Ordered list of `(host, port)` endpoints to try:
  /// 1. Primary `host:port`
  /// 2. Primary `host` with each `fallbackPorts`
  /// 3. `fallbackHost` (if configured) with `port` and each `fallbackPorts`
  List<SshEndpoint> candidateEndpoints() {
    final endpoints = <SshEndpoint>[];
    final seen = <SshEndpoint>{};

    void addIfNew(String h, int p) {
      final trimmed = h.trim();
      if (trimmed.isEmpty || p < 1 || p > 65535) return;
      final ep = SshEndpoint(trimmed, p);
      if (seen.add(ep)) {
        endpoints.add(ep);
      }
    }

    addIfNew(host, port);
    for (final p in fallbackPorts) {
      addIfNew(host, p);
    }

    final fb = fallbackHost?.trim();
    if (fb != null && fb.isNotEmpty) {
      addIfNew(fb, port);
      for (final p in fallbackPorts) {
        addIfNew(fb, p);
      }
    }
    return endpoints;
  }

  VpsHost copyWith({
    String? id,
    String? name,
    String? host,
    int? port,
    String? username,
    SshAuthType? authType,
    String? group,
    List<String>? tags,
    String? note,
    String? identityFilePath,
    List<int>? fallbackPorts,
    String? fallbackHost,
    bool clearFallbackHost = false,
  }) {
    return VpsHost(
      id: id ?? this.id,
      name: name ?? this.name,
      host: host ?? this.host,
      port: port ?? this.port,
      username: username ?? this.username,
      authType: authType ?? this.authType,
      group: group ?? this.group,
      tags: tags ?? this.tags,
      note: note ?? this.note,
      identityFilePath: identityFilePath ?? this.identityFilePath,
      fallbackPorts: fallbackPorts ?? this.fallbackPorts,
      fallbackHost:
          clearFallbackHost ? null : (fallbackHost ?? this.fallbackHost),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'host': host,
        'port': port,
        'username': username,
        'authType': authType.name,
        'group': group,
        'tags': tags,
        'note': note,
        if (identityFilePath != null) 'identityFilePath': identityFilePath,
        if (fallbackPorts.isNotEmpty) 'fallbackPorts': fallbackPorts,
        if (fallbackHost != null && fallbackHost!.trim().isNotEmpty)
          'fallbackHost': fallbackHost!.trim(),
      };

  factory VpsHost.fromJson(Map<String, dynamic> json) {
    return VpsHost(
      id: json['id'] as String,
      name: json['name'] as String? ?? json['host'] as String,
      host: json['host'] as String,
      port: (json['port'] as num?)?.toInt() ?? 22,
      username: json['username'] as String? ?? 'root',
      authType: SshAuthType.values.firstWhere(
        (e) => e.name == json['authType'],
        orElse: () => SshAuthType.privateKey,
      ),
      group: json['group'] as String? ?? '默认分组',
      tags: (json['tags'] as List<dynamic>?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      note: json['note'] as String? ?? '',
      identityFilePath: json['identityFilePath'] as String?,
      fallbackPorts: (json['fallbackPorts'] as List<dynamic>?)
              ?.map((e) => (e as num).toInt())
              .where((p) => p >= 1 && p <= 65535)
              .toList() ??
          const [],
      fallbackHost: (json['fallbackHost'] as String?)?.trim().isEmpty == true
          ? null
          : (json['fallbackHost'] as String?)?.trim(),
    );
  }
}

class HostSecret {
  const HostSecret({
    this.password,
    this.privateKey,
    this.passphrase,
  });

  final String? password;
  final String? privateKey;
  final String? passphrase;

  Map<String, dynamic> toJson() => {
        if (password != null) 'password': password,
        if (privateKey != null) 'privateKey': privateKey,
        if (passphrase != null) 'passphrase': passphrase,
      };

  factory HostSecret.fromJson(Map<String, dynamic> json) => HostSecret(
        password: json['password'] as String?,
        privateKey: json['privateKey'] as String?,
        passphrase: json['passphrase'] as String?,
      );
}
