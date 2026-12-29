import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/models/port_forward_rule.dart';
import '../../core/models/service_models.dart';
import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

enum _PortScopeFilter { all, publicOnly, localOnly }

class PortsPanel extends ConsumerStatefulWidget {
  const PortsPanel({
    super.key,
    required this.host,
    required this.onJumpToTunnels,
  });

  final VpsHost? host;
  final VoidCallback onJumpToTunnels;

  @override
  ConsumerState<PortsPanel> createState() => _PortsPanelState();
}

class _PortsPanelState extends ConsumerState<PortsPanel> {
  final TextEditingController _searchCtrl = TextEditingController();
  _PortScopeFilter _scope = _PortScopeFilter.all;
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _createAndStartTunnel(VpsHost host, ListeningPortInfo info) async {
    final existing = (ref.read(portForwardsProvider).value ?? const [])
        .where(
          (r) =>
              r.remotePort == info.port &&
              (r.hostId == null || r.hostId == host.id),
        )
        .firstOrNull;

    final rule = existing ??
        PortForwardRule(
          id: const Uuid().v4(),
          name: info.processName.isNotEmpty
              ? '${info.processName} (${info.port})'
              : '端口 ${info.port}',
          localPort: info.port,
          remoteHost: '127.0.0.1',
          remotePort: info.port,
          hostId: host.id,
        );

    if (existing == null) {
      await ref.read(portForwardsProvider.notifier).upsertRule(rule);
    }
    await ref.read(tunnelStatesProvider.notifier).startTunnel(rule, host);
    if (!mounted) return;
    widget.onJumpToTunnels();
  }

  Future<void> _killProcess(VpsHost host, ListeningPortInfo info) async {
    if (info.pid == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('释放端口'),
        content: Text(
          '确定强制结束进程 ${info.processName.isNotEmpty ? info.processName : "PID ${info.pid}"} (PID ${info.pid}) 以释放端口 ${info.port} 吗？',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: context.palette.danger,
            ),
            child: const Text('结束进程'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    await ref.read(executionLogsProvider.notifier).runRawCommand(
          host: host,
          commandId: 'kill-port-${info.port}',
          title: '释放端口 ${info.port} (PID ${info.pid})',
          shellCommand:
              'sudo -n kill -9 ${info.pid} 2>/dev/null || kill -9 ${info.pid}',
        );
    if (!mounted) return;
    await ref.read(portsMapProvider.notifier).refreshHost(host);
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final host = widget.host;
    if (host == null) {
      return Center(
        child: Text(
          '请先选择一台 VPS 主机',
          style: TextStyle(fontSize: 13, color: p.textMuted),
        ),
      );
    }

    final portsAsync = ref.watch(portsMapProvider)[host.id];
    final allPorts = portsAsync?.value ?? const <ListeningPortInfo>[];

    final kw = _query.trim().toLowerCase();
    final filtered = allPorts.where((item) {
      if (_scope == _PortScopeFilter.publicOnly && item.isLocalOnly) {
        return false;
      }
      if (_scope == _PortScopeFilter.localOnly && !item.isLocalOnly) {
        return false;
      }
      if (kw.isNotEmpty) {
        final matchPort = item.port.toString().contains(kw);
        final matchProc = item.processName.toLowerCase().contains(kw);
        final matchAddr = item.bindAddress.toLowerCase().contains(kw);
        final matchProto = item.protocol.toLowerCase().contains(kw);
        if (!matchPort && !matchProc && !matchAddr && !matchProto) {
          return false;
        }
      }
      return true;
    }).toList();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 20),
      children: [
        Row(
          children: [
            _FilterPill(
              label: '全部 (${allPorts.length})',
              selected: _scope == _PortScopeFilter.all,
              onTap: () => setState(() => _scope = _PortScopeFilter.all),
            ),
            const SizedBox(width: 6),
            _FilterPill(
              label: '公网 (${allPorts.where((e) => !e.isLocalOnly).length})',
              selected: _scope == _PortScopeFilter.publicOnly,
              onTap: () => setState(() => _scope = _PortScopeFilter.publicOnly),
            ),
            const SizedBox(width: 6),
            _FilterPill(
              label: '仅本机 (${allPorts.where((e) => e.isLocalOnly).length})',
              selected: _scope == _PortScopeFilter.localOnly,
              onTap: () => setState(() => _scope = _PortScopeFilter.localOnly),
            ),
            const Spacer(),
            Container(
              width: 170,
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(7),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  Icon(Icons.search, size: 13.5, color: p.textMuted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Transform.translate(
                      offset: const Offset(0, -1.5),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _query = v),
                        maxLines: 1,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.0,
                          color: p.textPrimary,
                        ),
                        decoration: InputDecoration(
                          isCollapsed: true,
                          isDense: true,
                          filled: false,
                          border: InputBorder.none,
                          hintText: '搜索端口 / 进程',
                          hintStyle: TextStyle(
                            fontSize: 11.5,
                            height: 1.0,
                            color: p.textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () =>
                  ref.read(portsMapProvider.notifier).refreshHost(host),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 28),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              icon: const Icon(Icons.refresh, size: 14),
              label: const Text('刷新', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (portsAsync == null || portsAsync.isLoading)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 28),
            child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
          )
        else if (portsAsync.hasError)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Text(
              '探测监听端口失败：${portsAsync.error}',
              style: TextStyle(fontSize: 12.5, color: p.danger),
            ),
          )
        else if (filtered.isEmpty)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 34),
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: p.border),
            ),
            child: Text(
              '没有匹配的监听端口',
              style: TextStyle(fontSize: 12.5, color: p.textMuted),
            ),
          )
        else
          Container(
            decoration: BoxDecoration(
              color: p.surface,
              borderRadius: BorderRadius.circular(11),
              border: Border.all(color: p.border),
            ),
            child: Column(
              children: [
                for (var i = 0; i < filtered.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: p.border),
                  _PortRow(
                    info: filtered[i],
                    onTunnel: filtered[i].protocol == 'tcp'
                        ? () => _createAndStartTunnel(host, filtered[i])
                        : null,
                    onCopy: () {
                      final addr = filtered[i].isLocalOnly
                          ? '127.0.0.1:${filtered[i].port}'
                          : 'http://${host.host}:${filtered[i].port}';
                      Clipboard.setData(ClipboardData(text: addr));
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已复制 $addr')),
                      );
                    },
                    onKill: filtered[i].pid != null
                        ? () => _killProcess(host, filtered[i])
                        : null,
                  ),
                ],
              ],
            ),
          ),
      ],
    );
  }
}

class _PortRow extends StatelessWidget {
  const _PortRow({
    required this.info,
    required this.onTunnel,
    required this.onCopy,
    required this.onKill,
  });

  final ListeningPortInfo info;
  final VoidCallback? onTunnel;
  final VoidCallback onCopy;
  final VoidCallback? onKill;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isTcp = info.protocol == 'tcp';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      child: Row(
        children: [
          Container(
            width: 38,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(vertical: 2),
            decoration: BoxDecoration(
              color: isTcp ? p.accentSoft : p.surfaceSubtle,
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              info.protocol.toUpperCase(),
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: isTcp ? p.accent : p.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 10),
          SizedBox(
            width: 68,
            child: Text(
              ':${info.port}',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: p.textPrimary,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
            decoration: BoxDecoration(
              color: info.isLocalOnly
                  ? p.surfaceSubtle
                  : p.warning.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              info.isLocalOnly ? '仅本机' : '公网',
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
                color: info.isLocalOnly ? p.textSecondary : p.warning,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  info.processName.isNotEmpty
                      ? '${info.processName}${info.pid != null ? "  ·  PID ${info.pid}" : ""}'
                      : '未知进程（可配置免密 sudo 查看）',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w500,
                    color: info.processName.isNotEmpty
                        ? p.textPrimary
                        : p.textMuted,
                  ),
                ),
                Text(
                  '监听地址：${info.bindAddress}',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 10.5,
                    color: p.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (onTunnel != null) ...[
            OutlinedButton.icon(
              onPressed: onTunnel,
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 26),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              icon: const Icon(Icons.swap_horiz, size: 13.5),
              label: const Text('建隧道', style: TextStyle(fontSize: 11.5)),
            ),
            const SizedBox(width: 6),
          ],
          IconButton(
            tooltip: '复制地址',
            onPressed: onCopy,
            visualDensity: VisualDensity.compact,
            icon: Icon(Icons.copy, size: 14.5, color: p.textSecondary),
          ),
          if (onKill != null)
            IconButton(
              tooltip: '结束进程释放端口',
              onPressed: onKill,
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.close, size: 15, color: p.danger),
            ),
        ],
      ),
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: selected ? p.accentSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(
            color: selected ? p.accent.withValues(alpha: 0.35) : p.border,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
            color: selected ? p.accent : p.textSecondary,
          ),
        ),
      ),
    );
  }
}
