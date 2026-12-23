import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_settings.dart';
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

    // One-time seamless migration to inject commands extracted from work-problem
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

  /// Curated commands extracted from ~/Documents/work-problem manuals & scripts.
  static List<QuickCommand> defaultPresetCommands() => const [
        // ── 博客与新闻 ──────────────────────────────────────────
        QuickCommand(
          id: 'work-blog-deploy',
          title: '发布 Astro 博客',
          description: '拉取 tomato.astro、Docker 构建、备份并发布（保留 clash.yaml）',
          category: CommandCategory.blog,
          command: 'bash /home/ubuntu/deploy-blog.sh',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-news-update',
          title: '更新新闻 API (tomato.news)',
          description: '拉取最新仓库代码并重新构建启动 tomato-news 容器',
          category: CommandCategory.blog,
          workingDir: '/opt/tomato-news',
          command: 'sudo git pull && sudo docker compose up -d --build',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-news-restart',
          title: '重启新闻 API 容器',
          description: '更新知乎 Cookie (.env) 后重启 tomato-news',
          category: CommandCategory.blog,
          workingDir: '/opt/tomato-news',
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
          description: '查看 /opt/selfhosted（Glance/Kuma/Miniflux/RSSHub）状态与占用',
          category: CommandCategory.docker,
          workingDir: '/opt/selfhosted',
          command: 'docker compose ps && echo "---" && docker stats --no-stream',
          pinned: true,
        ),
        QuickCommand(
          id: 'work-selfhosted-restart',
          title: '重启自建服务容器',
          description: '重启 /opt/selfhosted 下指定服务（glance / uptime-kuma / miniflux / rsshub）',
          category: CommandCategory.docker,
          workingDir: '/opt/selfhosted',
          command: 'docker compose restart {{服务名:glance}}',
        ),
        QuickCommand(
          id: 'work-selfhosted-backup',
          title: '备份自建服务数据',
          description: '打包 /opt/selfhosted 数据与配置到 /tmp/selfhosted-backup-*.tar.gz',
          category: CommandCategory.docker,
          command:
              'sudo tar -czf /tmp/selfhosted-backup-\$(date +%Y%m%d).tar.gz /opt/selfhosted/data /opt/selfhosted/glance/glance.yml /opt/selfhosted/docker-compose.yml && ls -lh /tmp/selfhosted-backup-\$(date +%Y%m%d).tar.gz',
        ),
        QuickCommand(
          id: 'work-docker-logs',
          title: '查看容器最新日志',
          description: '查看指定 Docker 容器最近 N 行日志',
          category: CommandCategory.docker,
          command: 'docker logs --tail {{行数:100}} {{容器名:tomato-news}}',
        ),

        // ── 代理与网络 ──────────────────────────────────────────
        QuickCommand(
          id: 'work-proxy-check',
          title: '代理核心服务一键巡检',
          description: '检查 x-ui / hysteria-server / clash-converter / cf-probe 状态',
          category: CommandCategory.proxy,
          command:
              'for s in x-ui hysteria-server clash-converter cf-probe; do printf "%-18s %s\\n" "\$s" "\$(systemctl is-active \$s 2>/dev/null || echo not-found)"; done',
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
          title: '校验 clash.yaml 语法',
          description: '修改 /var/www/astro-blog/clash.yaml 后校验 YAML 合法性',
          category: CommandCategory.proxy,
          command:
              'python3 -c "import yaml;yaml.safe_load(open(\'/var/www/astro-blog/clash.yaml\'));print(\'OK: clash.yaml valid\')"',
        ),
        QuickCommand(
          id: 'work-ports-check',
          title: '检查关键监听端口',
          description: '查看 443 / 80 / 2096 / 8388 / 3000 / 900x 端口监听与进程',
          category: CommandCategory.proxy,
          command: 'sudo ss -tlnp | grep -E ":443|:80|:2096|:8388|:3000|:900"',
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
