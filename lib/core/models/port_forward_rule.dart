class PortForwardRule {
  const PortForwardRule({
    required this.id,
    required this.name,
    required this.localPort,
    this.remoteHost = '127.0.0.1',
    required this.remotePort,
    this.hostId,
    this.useHttps = false,
    this.path = '',
  });

  final String id;
  final String name;
  final int localPort;
  final String remoteHost;
  final int remotePort;

  /// If null, available on every host; otherwise scoped to a specific host.
  final String? hostId;
  final bool useHttps;
  final String path;

  String get localUrl {
    final scheme = useHttps ? 'https' : 'http';
    final cleanPath = path.trim();
    final normalizedPath = cleanPath.isEmpty
        ? ''
        : (cleanPath.startsWith('/') ? cleanPath : '/$cleanPath');
    return '$scheme://127.0.0.1:$localPort$normalizedPath';
  }

  String get mappingLabel => '127.0.0.1:$localPort → $remoteHost:$remotePort';

  PortForwardRule copyWith({
    String? id,
    String? name,
    int? localPort,
    String? remoteHost,
    int? remotePort,
    String? hostId,
    bool clearHostId = false,
    bool? useHttps,
    String? path,
  }) {
    return PortForwardRule(
      id: id ?? this.id,
      name: name ?? this.name,
      localPort: localPort ?? this.localPort,
      remoteHost: remoteHost ?? this.remoteHost,
      remotePort: remotePort ?? this.remotePort,
      hostId: clearHostId ? null : (hostId ?? this.hostId),
      useHttps: useHttps ?? this.useHttps,
      path: path ?? this.path,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'localPort': localPort,
        'remoteHost': remoteHost,
        'remotePort': remotePort,
        if (hostId != null) 'hostId': hostId,
        'useHttps': useHttps,
        'path': path,
      };

  factory PortForwardRule.fromJson(Map<String, dynamic> json) {
    return PortForwardRule(
      id: json['id'] as String,
      name: json['name'] as String? ?? '本地隧道',
      localPort: (json['localPort'] as num?)?.toInt() ?? 8080,
      remoteHost: json['remoteHost'] as String? ?? '127.0.0.1',
      remotePort: (json['remotePort'] as num?)?.toInt() ?? 8080,
      hostId: json['hostId'] as String?,
      useHttps: json['useHttps'] as bool? ?? false,
      path: json['path'] as String? ?? '',
    );
  }

  /// Common self-hosted local-only service presets for one-click tunneling.
  static List<PortForwardRule> defaultPresets() => const [
        PortForwardRule(
          id: 'pf-glance',
          name: 'Glance 仪表盘',
          localPort: 8080,
          remotePort: 8080,
        ),
        PortForwardRule(
          id: 'pf-uptime-kuma',
          name: 'Uptime Kuma',
          localPort: 8081,
          remotePort: 8081,
        ),
        PortForwardRule(
          id: 'pf-miniflux',
          name: 'Miniflux RSS',
          localPort: 8082,
          remotePort: 8082,
        ),
        PortForwardRule(
          id: 'pf-rsshub',
          name: 'RSSHub',
          localPort: 8083,
          remotePort: 8083,
        ),
        PortForwardRule(
          id: 'pf-cpa-manager',
          name: 'CPA Manager',
          localPort: 18317,
          remotePort: 18317,
        ),
        PortForwardRule(
          id: 'pf-3x-ui',
          name: '3x-ui 面板',
          localPort: 2053,
          remotePort: 2053,
        ),
      ];
}
