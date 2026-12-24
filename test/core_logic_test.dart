import 'package:test/test.dart';
import 'package:vps_pilot/core/models/port_forward_rule.dart';
import 'package:vps_pilot/core/models/quick_command.dart';
import 'package:vps_pilot/core/models/service_models.dart';
import 'package:vps_pilot/core/models/vps_host.dart';
import 'package:vps_pilot/core/services/update_service.dart';
import 'package:vps_pilot/core/ssh/proxy_ssh_socket.dart';
import 'package:vps_pilot/core/ssh/ssh_pool.dart';
import 'package:vps_pilot/core/utils/ssh_config_parser.dart';

void main() {
  group('QuickCommand template rendering', () {
    test('extracts variables from both workingDir and command', () {
      const cmd = QuickCommand(
        id: 'c1',
        title: 'Blog deploy',
        workingDir: '{{目录:/var/www/blog}}',
        command: 'git pull origin {{分支:main}} && {{构建命令:npm run build}}',
      );

      final vars = cmd.extractVariables();
      expect(vars.map((v) => v.name).toList(), ['目录', '分支', '构建命令']);
      expect(vars.map((v) => v.defaultValue).toList(), [
        '/var/www/blog',
        'main',
        'npm run build',
      ]);

      final rendered = cmd.render({
        '目录': '/srv/my-blog',
        '分支': 'prod',
      });
      expect(
        rendered,
        "cd '/srv/my-blog' && git pull origin prod && npm run build",
      );
    });
  });

  group('SshConfigParser', () {
    test('parses OpenSSH config and ignores wildcard entries', () {
      const raw = '''
# Sample ssh config
Host *
  ServerAliveInterval 60

Host blog-vps
  HostName 192.0.2.10
  User ubuntu
  Port 2222
  IdentityFile ~/.ssh/id_ed25519

Host hk-proxy
  HostName proxy.example.com
  User root
  IdentityFile "/Users/demo/My Keys/id_custom.key"
''';

      final hosts = SshConfigParser.parseOpenSshConfig(raw);
      expect(hosts.length, 2);
      expect(hosts[0].name, 'blog-vps');
      expect(hosts[0].host, '192.0.2.10');
      expect(hosts[0].username, 'ubuntu');
      expect(hosts[0].port, 2222);
      expect(hosts[0].identityFilePath, '~/.ssh/id_ed25519');
      expect(hosts[1].name, 'hk-proxy');
      expect(hosts[1].port, 22);
      expect(
        hosts[1].identityFilePath,
        '/Users/demo/My Keys/id_custom.key',
      );
    });

    test('round-trips JSON export and import bundle', () {
      final hosts = [
        const VpsHost(id: 'h1', name: 'Blog', host: '1.2.3.4', port: 22),
      ];
      final cmds = [
        const QuickCommand(
          id: 'cmd1',
          title: 'Restart Proxy',
          command: 'systemctl restart sing-box',
          category: CommandCategory.proxy,
        ),
      ];

      final exported = SshConfigParser.exportBundleJson(
        hosts: hosts,
        commands: cmds,
      );
      final imported = SshConfigParser.importBundleJson(exported);
      expect(imported.hosts.length, 1);
      expect(imported.hosts.first.name, 'Blog');
      expect(imported.commands.length, 1);
      expect(imported.commands.first.category, CommandCategory.proxy);
    });
  });

  group('Quick SSH paste and ANSI strip', () {
    test('parses ssh command string into host fields', () {
      final parsed = ParsedSshQuickInput.tryParse(
        'ssh -p 2222 ubuntu@blog.example.com -i ~/.ssh/id_ed25519',
      );
      expect(parsed, isNotNull);
      expect(parsed!.host, 'blog.example.com');
      expect(parsed.port, 2222);
      expect(parsed.username, 'ubuntu');
      expect(parsed.identityFilePath, '~/.ssh/id_ed25519');
    });

    test('strips ANSI escape codes cleanly', () {
      expect(SshPool.stripAnsi('\x1B[32mactive\x1B[0m'), 'active');
    });

    test('parses non-hashed hosts from known_hosts', () {
      const sample = '''
|1|hashed== ssh-ed25519 AAAA
[192.0.2.50]:2222 ssh-ed25519 AAAA
blog.example.com,198.51.100.10 ssh-rsa AAAA
''';
      final hosts = SshConfigParser.parseKnownHosts(
        sample,
        defaultKeyPath: '/Users/demo/.ssh/id_ed25519',
      );
      expect(hosts.length, 3);
      expect(hosts[0].host, '192.0.2.50');
      expect(hosts[0].port, 2222);
      expect(hosts[0].identityFilePath, '/Users/demo/.ssh/id_ed25519');
    });

    test('compares semantic version strings accurately', () {
      expect(UpdateService.isNewerVersion('v1.0.1', '1.0.0'), isTrue);
      expect(UpdateService.isNewerVersion('1.2.0', '1.1.9'), isTrue);
      expect(UpdateService.isNewerVersion('v1.0.0', '1.0.0'), isFalse);
      expect(UpdateService.isNewerVersion('0.9.9', '1.0.0'), isFalse);
    });
  });

  group('VpsHost multi-port & fallback endpoints', () {
    test('parses comma/space separated port lists safely', () {
      expect(VpsHost.parsePortList('22, 2222，2022; 22 abc 99999 -1'), [
        22,
        2222,
        2022,
      ]);
      expect(VpsHost.parsePortList(''), isEmpty);
    });

    test('builds ordered deduplicated candidate endpoints', () {
      const host = VpsHost(
        id: 'h1',
        name: 'vps1',
        host: '1.2.3.4',
        port: 22,
        fallbackPorts: [2222, 22, 2022],
        fallbackHost: '100.64.0.10',
      );
      expect(
        host.candidateEndpoints().map((e) => e.label).toList(),
        [
          '1.2.3.4:22',
          '1.2.3.4:2222',
          '1.2.3.4:2022',
          '100.64.0.10:22',
          '100.64.0.10:2222',
          '100.64.0.10:2022',
        ],
      );

      final roundTripped = VpsHost.fromJson(host.toJson());
      expect(roundTripped.fallbackPorts, [2222, 22, 2022]);
      expect(roundTripped.fallbackHost, '100.64.0.10');
    });
  });

  group('SSH Proxy & Port Forwarding', () {
    test('identifies private LAN and Tailscale CGNAT hosts for proxy bypass',
        () {
      expect(SshProxyConfig.isPrivateOrTailscaleHost('127.0.0.1'), isTrue);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('192.168.1.10'), isTrue);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('10.0.0.5'), isTrue);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('172.16.5.2'), isTrue);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('100.64.0.10'), isTrue);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('192.0.2.10'), isFalse);
      expect(SshProxyConfig.isPrivateOrTailscaleHost('198.51.100.10'), isFalse);
    });

    test('formats PortForwardRule local URL and round-trips JSON', () {
      const rule = PortForwardRule(
        id: 'pf-1',
        name: '3x-ui',
        localPort: 2053,
        remotePort: 2053,
        useHttps: true,
        path: 'panel',
      );
      expect(rule.localUrl, 'https://127.0.0.1:2053/panel');
      final restored = PortForwardRule.fromJson(rule.toJson());
      expect(restored.localPort, 2053);
      expect(restored.remoteHost, '127.0.0.1');
      expect(restored.useHttps, isTrue);
      expect(restored.localUrl, 'https://127.0.0.1:2053/panel');
    });
  });
}
