import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:xterm/xterm.dart';

import '../../core/models/vps_host.dart';
import '../../core/state/app_providers.dart';
import '../../core/theme/app_theme.dart';

class TerminalPage extends ConsumerStatefulWidget {
  const TerminalPage({super.key, required this.host});

  final VpsHost host;

  @override
  ConsumerState<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends ConsumerState<TerminalPage> {
  final Terminal _terminal = Terminal(maxLines: 5000);
  SSHSession? _session;
  StreamSubscription<List<int>>? _stdoutSub;
  StreamSubscription<List<int>>? _stderrSub;
  bool _connecting = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _initTerminal();
  }

  Future<void> _initTerminal() async {
    setState(() {
      _connecting = true;
      _error = null;
    });
    try {
      final secret =
          await ref.read(appStorageProvider).loadHostSecret(widget.host.id);
      final client =
          await ref.read(sshPoolProvider).getClient(widget.host, secret);
      final session = await client.shell(
        pty: SSHPtyConfig(
          width: _terminal.viewWidth,
          height: _terminal.viewHeight,
        ),
      );
      _session = session;

      _terminal.onResize = (w, h, pw, ph) {
        session.resizeTerminal(w, h, pw, ph);
      };

      _terminal.onOutput = (data) {
        session.write(Uint8List.fromList(utf8.encode(data)));
      };

      _stdoutSub = session.stdout.cast<List<int>>().listen((data) {
        _terminal.write(utf8.decode(data, allowMalformed: true));
      });
      _stderrSub = session.stderr.cast<List<int>>().listen((data) {
        _terminal.write(utf8.decode(data, allowMalformed: true));
      });

      if (mounted) {
        setState(() => _connecting = false);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _connecting = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  void dispose() {
    _stdoutSub?.cancel();
    _stderrSub?.cancel();
    _session?.close();
    super.dispose();
  }

  void _sendRaw(String seq) {
    _session?.write(Uint8List.fromList(utf8.encode(seq)));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final isDesktop =
        Platform.isMacOS || Platform.isWindows || Platform.isLinux;

    return Scaffold(
      body: Column(
        children: [
          Container(
            height: isDesktop ? 40 : 52,
            padding: EdgeInsets.only(
              left: Platform.isMacOS ? 76 : 8,
              right: 8,
            ),
            decoration: BoxDecoration(
              color: p.surface,
              border: Border(bottom: BorderSide(color: p.border)),
            ),
            child: SafeArea(
              bottom: false,
              top: !isDesktop,
              child: Row(
                children: [
                  IconButton(
                    tooltip: '返回',
                    onPressed: () => Navigator.of(context).pop(),
                    visualDensity: VisualDensity.compact,
                    icon: Icon(
                      Icons.arrow_back_ios_new,
                      size: 15,
                      color: p.textSecondary,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text(
                    '终端',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.textPrimary,
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(
                      '/',
                      style: TextStyle(fontSize: 13, color: p.textMuted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      '${widget.host.name} (${widget.host.addressLabel})',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: p.textSecondary,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: '重新连接',
                    onPressed: _initTerminal,
                    visualDensity: VisualDensity.compact,
                    icon: Icon(Icons.refresh, size: 16, color: p.textSecondary),
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: _connecting
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('SSH 连接失败：$_error'),
                              const SizedBox(height: 12),
                              FilledButton(
                                onPressed: _initTerminal,
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : TerminalView(
                        _terminal,
                        autofocus: true,
                      ),
          ),
          // Show touch quick-key toolbar on mobile platforms only.
          if (!isDesktop)
            SafeArea(
              top: false,
              child: Container(
                height: 44,
                color: p.surfaceSubtle,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  children: [
                    _QuickKeyChip(
                      label: 'Ctrl+C',
                      onTap: () => _sendRaw('\x03'),
                    ),
                    _QuickKeyChip(
                      label: 'Ctrl+D',
                      onTap: () => _sendRaw('\x04'),
                    ),
                    _QuickKeyChip(label: 'Tab', onTap: () => _sendRaw('\t')),
                    _QuickKeyChip(label: 'Esc', onTap: () => _sendRaw('\x1b')),
                    _QuickKeyChip(label: '↑', onTap: () => _sendRaw('\x1b[A')),
                    _QuickKeyChip(label: '↓', onTap: () => _sendRaw('\x1b[B')),
                    _QuickKeyChip(
                      label: 'clear',
                      onTap: () => _sendRaw('clear\n'),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _QuickKeyChip extends StatelessWidget {
  const _QuickKeyChip({required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
      child: ActionChip(
        label: Text(label, style: const TextStyle(fontSize: 12)),
        onPressed: onTap,
      ),
    );
  }
}
