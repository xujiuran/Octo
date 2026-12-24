import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
import '../models/host_snapshot.dart';
import '../models/port_forward_rule.dart';
import '../models/quick_command.dart';
import '../models/vps_host.dart';

class AppStorage {
  AppStorage({
    FlutterSecureStorage? secureStorage,
  }) : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static const _hostsKey = 'vps_pilot_hosts_v1';
  static const _commandsKey = 'vps_pilot_commands_v1';
  static const _workPresetsMigratedKey = 'vps_pilot_work_presets_v1';
  static const _paramMemoryKey = 'vps_pilot_param_memory_v1';
  static const _watchedServicesKey = 'vps_pilot_watched_services_v1';
  static const _settingsKey = 'vps_pilot_settings_v1';
  static const _portForwardsKey = 'vps_pilot_port_forwards_v1';
  static const _snapshotsKey = 'vps_pilot_snapshots_v1';
  static const _opsStatsKey = 'vps_pilot_ops_stats_v1';
  static const _secretPrefix = 'vps_pilot_secret_';

  static const List<String> defaultWatchedServices = [
    'x-ui',
    'hysteria-server',
    'clash-converter',
    'cf-probe',
    'nginx',
    'docker',
    'tailscaled',
    'sing-box',
    'xray',
    'caddy',
  ];

  final FlutterSecureStorage _secureStorage;

  Future<List<VpsHost>> loadHosts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_hostsKey);
    if (raw == null || raw.isEmpty) return [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => VpsHost.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> saveHosts(List<VpsHost> hosts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _hostsKey,
      jsonEncode(hosts.map((h) => h.toJson()).toList()),
    );
  }

  Future<HostSecret> loadHostSecret(String hostId) async {
    try {
      final raw = await _secureStorage.read(key: '$_secretPrefix$hostId');
      if (raw == null || raw.isEmpty) return const HostSecret();
      return HostSecret.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const HostSecret();
    }
  }

  Future<void> saveHostSecret(String hostId, HostSecret secret) async {
    try {
      await _secureStorage.write(
        key: '$_secretPrefix$hostId',
        value: jsonEncode(secret.toJson()),
      );
    } catch (_) {
      // Fallback ignored in test environments without platform secure storage.
    }
  }

  Future<void> deleteHostSecret(String hostId) async {
    try {
      await _secureStorage.delete(key: '$_secretPrefix$hostId');
    } catch (_) {}
  }

  Future<List<QuickCommand>> loadCommands() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_commandsKey);
    if (raw == null || raw.isEmpty) {
      final defaults = defaultPresetCommands();
      await saveCommands(defaults);
      await prefs.setBool(_workPresetsMigratedKey, true);
      return defaults;
    }

    final list = (jsonDecode(raw) as List<dynamic>)
        .map((e) => QuickCommand.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();

    // One-time seamless migration to inject curated default commands
    // while preserving any custom commands the user already created.
    if (prefs.getBool(_workPresetsMigratedKey) != true) {
      final userCustom =
          list.where((c) => !c.id.startsWith('preset-')).toList();
      final merged = [...defaultPresetCommands(), ...userCustom];
      await saveCommands(merged);
      await prefs.setBool(_workPresetsMigratedKey, true);
      return merged;
    }

    return list;
  }

  Future<void> saveCommands(List<QuickCommand> commands) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _commandsKey,
      jsonEncode(commands.map((c) => c.toJson()).toList()),
    );
  }

  /// Loads remembered parameter values keyed by `hostId::commandId`.
  Future<Map<String, Map<String, String>>> loadParamMemory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_paramMemoryKey);
    if (raw == null || raw.isEmpty) return {};
    final decoded = jsonDecode(raw) as Map<String, dynamic>;
    return decoded.map(
      (k, v) => MapEntry(
        k,
        Map<String, dynamic>.from(v as Map)
            .map((pk, pv) => MapEntry(pk, pv.toString())),
      ),
    );
  }

  Future<void> saveParamMemory(
    Map<String, Map<String, String>> memory,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_paramMemoryKey, jsonEncode(memory));
  }

  Future<List<String>> loadWatchedServices() async {
    final prefs = await SharedPreferences.getInstance();
    final list = prefs.getStringList(_watchedServicesKey);
    if (list == null || list.isEmpty) {
      return [...defaultWatchedServices];
    }
    // Ensure newly added core services are merged once without duplicates.
    final merged = [...list];
    var changed = false;
    for (final svc in const ['x-ui', 'hysteria-server', 'clash-converter', 'cf-probe', 'tailscaled']) {
      if (!merged.contains(svc)) {
        merged.insert(0, svc);
        changed = true;
      }
    }
    if (changed) {
      await saveWatchedServices(merged);
    }
    return merged;
  }

  Future<void> saveWatchedServices(List<String> services) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_watchedServicesKey, services);
  }

  Future<AppSettings> loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_settingsKey);
    if (raw == null || raw.isEmpty) return const AppSettings();
    try {
      return AppSettings.fromJson(
        Map<String, dynamic>.from(jsonDecode(raw) as Map),
      );
    } catch (_) {
      return const AppSettings();
    }
  }

  Future<void> saveSettings(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_settingsKey, jsonEncode(settings.toJson()));
  }

  Future<List<PortForwardRule>> loadPortForwards() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_portForwardsKey);
    if (raw == null || raw.isEmpty) {
      final defaults = PortForwardRule.defaultPresets();
      await savePortForwards(defaults);
      return defaults;
    }
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map(
          (e) => PortForwardRule.fromJson(Map<String, dynamic>.from(e as Map)),
        )
        .toList();
  }

  Future<void> savePortForwards(List<PortForwardRule> rules) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _portForwardsKey,
      jsonEncode(rules.map((r) => r.toJson()).toList()),
    );
  }

  Future<List<HostSnapshot>> loadSnapshots() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_snapshotsKey);
    if (raw == null || raw.isEmpty) return const [];
    final list = jsonDecode(raw) as List<dynamic>;
    return list
        .map((e) => HostSnapshot.fromJson(Map<String, dynamic>.from(e as Map)))
        .toList();
  }

  Future<void> saveSnapshots(List<HostSnapshot> snapshots) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _snapshotsKey,
      jsonEncode(snapshots.map((s) => s.toJson()).toList()),
    );
  }

  Future<OpsStats> loadOpsStats() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_opsStatsKey);
    if (raw == null || raw.isEmpty) return const OpsStats();
    return OpsStats.fromJson(
      Map<String, dynamic>.from(jsonDecode(raw) as Map),
    );
  }

  Future<void> saveOpsStats(OpsStats stats) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_opsStatsKey, jsonEncode(stats.toJson()));
  }

  /// Curated generic VPS management command presets.
  static List<QuickCommand> defaultPresetCommands() => const [
        // ── 博客与站点 ──────────────────────────────────────────
        QuickCommand(
          id: 'work-blog-deploy',
          title: '发布静态博客',
          description: '执行站点构建与发布脚本',
          category: CommandCategory.blog,
          command: 'bash {{脚本路径:~/deploy-blog.sh}}',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-news-update',
          title: '更新站点容器 (Git + Compose)',
          description: '拉取最新仓库代码并重新构建启动 Docker Compose 服务',
          category: CommandCategory.blog,
          workingDir: '{{项目目录:/opt/my-app}}',
          command: 'sudo git pull && sudo docker compose up -d --build',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-news-restart',
          title: '重启站点容器',
          description: '修改 .env 或配置后重启 Docker Compose 服务',
          category: CommandCategory.blog,
          workingDir: '{{项目目录:/opt/my-app}}',
          command: 'sudo docker compose restart',
        ),
        QuickCommand(
          id: 'work-nginx-reload',
          title: '校验并重载 Nginx',
          description: 'nginx -t 检查无误后平滑重载配置',
          category: CommandCategory.blog,
          command: 'sudo nginx -t && sudo systemctl reload nginx',
          confirmBeforeRun: true,
        ),

        // ── Docker 与自建服务 ───────────────────────────────────
        QuickCommand(
          id: 'work-selfhosted-status',
          title: '自建服务状态与内存',
          description: '查看 Docker Compose 自建服务运行状态与资源占用',
          category: CommandCategory.docker,
          workingDir: '{{项目目录:/opt/selfhosted}}',
          command: 'docker compose ps && echo "---" && docker stats --no-stream',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-selfhosted-restart',
          title: '重启自建服务容器',
          description: '重启 Docker Compose 下的指定服务容器',
          category: CommandCategory.docker,
          workingDir: '{{项目目录:/opt/selfhosted}}',
          command: 'docker compose restart {{服务名:glance}}',
        ),
        QuickCommand(
          id: 'work-selfhosted-backup',
          title: '备份自建服务数据',
          description: '打包服务目录与 docker-compose.yml 到 /tmp 备份包',
          category: CommandCategory.docker,
          command:
              'sudo tar -czf /tmp/selfhosted-backup-\$(date +%Y%m%d).tar.gz {{备份目录:/opt/selfhosted}} && ls -lh /tmp/selfhosted-backup-\$(date +%Y%m%d).tar.gz',
        ),
        QuickCommand(
          id: 'work-docker-logs',
          title: '查看容器最新日志',
          description: '查看指定 Docker 容器最近 N 行日志',
          category: CommandCategory.docker,
          command: 'docker logs --tail {{行数:100}} {{容器名:nginx}}',
        ),

        // ── 代理与网络 ──────────────────────────────────────────
        QuickCommand(
          id: 'work-proxy-check',
          title: '代理核心服务一键巡检',
          description: '检查常用代理与网络服务运行状态',
          category: CommandCategory.proxy,
          command:
              'for s in x-ui hysteria-server sing-box xray caddy nginx; do printf "%-18s %s\\n" "\$s" "\$(systemctl is-active \$s 2>/dev/null || echo not-found)"; done',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-proxy-restart',
          title: '重启代理服务并看日志',
          description: '重启指定代理服务并输出最近 30 行 journalctl 日志',
          category: CommandCategory.proxy,
          command:
              'sudo systemctl restart {{服务名:hysteria-server}} && journalctl -u {{服务名:hysteria-server}} -n 30 --no-pager',
          confirmBeforeRun: true,
        ),
        QuickCommand(
          id: 'work-clash-validate',
          title: '校验 YAML 配置文件语法',
          description: '校验指定 YAML 配置文件格式是否合法',
          category: CommandCategory.proxy,
          command:
              'python3 -c "import yaml;yaml.safe_load(open(\'{{YAML路径:/etc/clash/config.yaml}}\'));print(\'OK: yaml valid\')"',
        ),
        QuickCommand(
          id: 'work-ports-check',
          title: '检查监听端口与进程',
          description: '列出当前主机所有 TCP 监听端口及对应进程',
          category: CommandCategory.proxy,
          command: 'sudo ss -tlnp',
        ),
        QuickCommand(
          id: 'work-tailscale-status',
          title: 'Tailscale 组网状态',
          description: '查看 Tailscale 节点连接与直连状态',
          category: CommandCategory.proxy,
          command: 'tailscale status | head -n 10',
        ),

        // ── 系统与探针 ──────────────────────────────────────────
        QuickCommand(
          id: 'work-probe-status',
          title: '探针状态 (cf-probe)',
          description: '查看 CF-Server-Monitor 探针状态（自动兼容主/备节点）',
          category: CommandCategory.system,
          command:
              'systemctl status cf-probe --no-pager 2>/dev/null || systemctl --user status cf-probe --no-pager',
        ),
        QuickCommand(
          id: 'work-iptables-list',
          title: '查看防火墙规则',
          description: '列出当前 iptables INPUT 放行规则',
          category: CommandCategory.system,
          command: 'sudo iptables -S INPUT',
        ),
        QuickCommand(
          id: 'work-disk-check',
          title: '磁盘与服务目录占用',
          description: '查看磁盘剩余空间及 /opt、/var/www 占用排行',
          category: CommandCategory.system,
          command:
              'df -h && echo "---" && sudo du -h --max-depth=1 /opt /var/www 2>/dev/null | sort -hr | head -n 12',
        ),
      ];
}
