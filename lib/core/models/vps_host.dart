enum SshAuthType { password, privateKey }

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

  String get addressLabel => '$username@$host:$port';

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
