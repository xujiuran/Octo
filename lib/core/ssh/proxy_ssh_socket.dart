import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dartssh2/dartssh2.dart';

enum SshProxyMode {
  none('关闭'),
  socks5('SOCKS5'),
  http('HTTP');

  const SshProxyMode(this.label);
  final String label;
}

class SshProxyConfig {
  const SshProxyConfig({
    this.mode = SshProxyMode.none,
    this.host = '127.0.0.1',
    this.port = 7897,
    this.bypassPrivate = true,
  });

  final SshProxyMode mode;
  final String host;
  final int port;
  final bool bypassPrivate;

  bool get isEnabled =>
      mode != SshProxyMode.none &&
      host.trim().isNotEmpty &&
      port >= 1 &&
      port <= 65535;

  /// Returns true when [targetHost] is a loopback, LAN private IP, or
  /// Tailscale CGNAT (`100.64.0.0/10`) address and should bypass proxy.
  bool shouldBypass(String targetHost) {
    if (!bypassPrivate) return false;
    return isPrivateOrTailscaleHost(targetHost);
  }

  static bool isPrivateOrTailscaleHost(String rawHost) {
    final h = rawHost.trim().toLowerCase();
    if (h == 'localhost' || h.endsWith('.local') || h == '::1') return true;
    final parts = h.split('.');
    if (parts.length != 4) return false;
    final octets = parts.map(int.tryParse).toList();
    if (octets.any((o) => o == null || o < 0 || o > 255)) return false;
    final a = octets[0]!;
    final b = octets[1]!;
    if (a == 127 || a == 10) return true;
    if (a == 192 && b == 168) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    // Tailscale / CGNAT 100.64.0.0/10 (100.64.0.0 - 100.127.255.255)
    if (a == 100 && b >= 64 && b <= 127) return true;
    return false;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SshProxyConfig &&
          mode == other.mode &&
          host == other.host &&
          port == other.port &&
          bypassPrivate == other.bypassPrivate;

  @override
  int get hashCode => Object.hash(mode, host, port, bypassPrivate);
}

class DetectedSystemProxy {
  const DetectedSystemProxy({
    required this.mode,
    required this.host,
    required this.port,
  });

  final SshProxyMode mode;
  final String host;
  final int port;
}

/// Custom [SSHSocket] implementation that supports dialing SSH through a
/// local SOCKS5 (RFC 1928) or HTTP CONNECT proxy, while preserving any bytes
/// buffered after the proxy handshake (such as an early SSH banner).
class ProxySshSocket implements SSHSocket {
  ProxySshSocket._(
    this._socket,
    this._stream,
    this._sub,
  );

  final Socket _socket;
  final Stream<Uint8List> _stream;
  final StreamSubscription<Uint8List> _sub;

  @override
  Stream<Uint8List> get stream => _stream;

  @override
  StreamSink<List<int>> get sink => _socket;

  @override
  Future<void> get done => _socket.done;

  @override
  Future<void> close() async {
    await _sub.cancel();
    await _socket.close();
  }

  @override
  void destroy() {
    unawaited(_sub.cancel());
    _socket.destroy();
  }

  @override
  Future<void> flush() async {
    await _socket.flush();
  }

  /// Connects either directly via [SSHSocket.connect] or through [proxy].
  static Future<SSHSocket> connect(
    String targetHost,
    int targetPort, {
    SshProxyConfig? proxy,
    Duration timeout = const Duration(seconds: 10),
  }) async {
    if (proxy == null || !proxy.isEnabled || proxy.shouldBypass(targetHost)) {
      return SSHSocket.connect(targetHost, targetPort, timeout: timeout);
    }

    final socket = await Socket.connect(
      proxy.host.trim(),
      proxy.port,
      timeout: timeout,
    );

    final reader = _SocketHandshakeReader(socket);
    try {
      if (proxy.mode == SshProxyMode.socks5) {
        await _handshakeSocks5(
          socket,
          reader,
          targetHost,
          targetPort,
          timeout,
        );
      } else {
        await _handshakeHttpConnect(
          socket,
          reader,
          targetHost,
          targetPort,
          timeout,
        );
      }
      final (stream, sub) = reader.detachToStream();
      return ProxySshSocket._(socket, stream, sub);
    } catch (e) {
      await reader.cancel();
      socket.destroy();
      rethrow;
    }
  }

  static Future<void> _handshakeSocks5(
    Socket socket,
    _SocketHandshakeReader reader,
    String targetHost,
    int targetPort,
    Duration timeout,
  ) async {
    // 1. Greeting: VER=5, NMETHODS=1, METHOD=0 (No Auth)
    socket.add(const [0x05, 0x01, 0x00]);
    await socket.flush();

    final methodReply = await reader.readExact(2, timeout);
    if (methodReply[0] != 0x05) {
      throw SocketException(
        'SOCKS5 代理握手失败：无效响应版本 (${methodReply[0]})',
      );
    }
    if (methodReply[1] != 0x00) {
      throw SocketException(
        'SOCKS5 代理拒绝无认证连接 (method=${methodReply[1]})',
      );
    }

    // 2. CONNECT request
    final req = BytesBuilder();
    req.add(const [0x05, 0x01, 0x00]); // VER=5, CMD=CONNECT, RSV=0

    final parsedIp = InternetAddress.tryParse(targetHost);
    if (parsedIp != null && parsedIp.type == InternetAddressType.IPv4) {
      req.addByte(0x01); // IPv4
      req.add(parsedIp.rawAddress);
    } else if (parsedIp != null && parsedIp.type == InternetAddressType.IPv6) {
      req.addByte(0x04); // IPv6
      req.add(parsedIp.rawAddress);
    } else {
      final domainBytes = utf8.encode(targetHost);
      if (domainBytes.length > 255) {
        throw const SocketException('目标域名过长，无法通过 SOCKS5 连接');
      }
      req.addByte(0x03); // Domain name
      req.addByte(domainBytes.length);
      req.add(domainBytes);
    }
    req.addByte((targetPort >> 8) & 0xFF);
    req.addByte(targetPort & 0xFF);

    socket.add(req.toBytes());
    await socket.flush();

    // 3. CONNECT reply header: VER, REP, RSV, ATYP
    final header = await reader.readExact(4, timeout);
    if (header[0] != 0x05) {
      throw const SocketException('SOCKS5 代理返回了无效的 CONNECT 响应');
    }
    if (header[1] != 0x00) {
      throw SocketException(
        'SOCKS5 代理连接 $targetHost:$targetPort 失败 (REP=0x${header[1].toRadixString(16)})',
      );
    }

    // Consume BND.ADDR + BND.PORT
    switch (header[3]) {
      case 0x01: // IPv4
        await reader.readExact(4 + 2, timeout);
      case 0x03: // Domain
        final len = (await reader.readExact(1, timeout))[0];
        await reader.readExact(len + 2, timeout);
      case 0x04: // IPv6
        await reader.readExact(16 + 2, timeout);
      default:
        throw SocketException('SOCKS5 代理返回了未知地址类型 (${header[3]})');
    }
  }

  static Future<void> _handshakeHttpConnect(
    Socket socket,
    _SocketHandshakeReader reader,
    String targetHost,
    int targetPort,
    Duration timeout,
  ) async {
    final hostHeader = targetHost.contains(':')
        ? '[$targetHost]:$targetPort'
        : '$targetHost:$targetPort';
    final request = 'CONNECT $hostHeader HTTP/1.1\r\n'
        'Host: $hostHeader\r\n'
        'Proxy-Connection: Keep-Alive\r\n'
        '\r\n';
    socket.add(ascii.encode(request));
    await socket.flush();

    final headerBytes = await reader.readUntilCrLfCrLf(timeout);
    final headerStr = ascii.decode(headerBytes, allowInvalid: true);
    final statusLine = headerStr.split('\r\n').first;
    if (!RegExp(r'^HTTP/\d\.\d\s+200\b').hasMatch(statusLine)) {
      throw SocketException('HTTP 代理 CONNECT 失败：$statusLine');
    }
  }

  /// Detects local system proxy (macOS `scutil --proxy` or env variables).
  static Future<DetectedSystemProxy?> detectSystemProxy() async {
    if (Platform.isMacOS) {
      try {
        final res = await Process.run('scutil', ['--proxy']);
        if (res.exitCode == 0) {
          final out = res.stdout.toString();
          String? readVal(String key) {
            final m = RegExp('$key\\s*:\\s*([^\\s\\n]+)').firstMatch(out);
            return m?.group(1)?.trim();
          }

          if (readVal('SOCKSEnable') == '1') {
            final host = readVal('SOCKSProxy');
            final port = int.tryParse(readVal('SOCKSPort') ?? '');
            if (host != null && port != null && port > 0) {
              return DetectedSystemProxy(
                mode: SshProxyMode.socks5,
                host: host,
                port: port,
              );
            }
          }
          if (readVal('HTTPEnable') == '1' || readVal('HTTPSEnable') == '1') {
            final host = readVal('HTTPProxy') ?? readVal('HTTPSProxy');
            final port = int.tryParse(
              readVal('HTTPPort') ?? readVal('HTTPSPort') ?? '',
            );
            if (host != null && port != null && port > 0) {
              return DetectedSystemProxy(
                mode: SshProxyMode.http,
                host: host,
                port: port,
              );
            }
          }
        }
      } catch (_) {}
    }

    // Fallback to environment variables.
    final env = Platform.environment;
    for (final key in ['ALL_PROXY', 'all_proxy', 'HTTPS_PROXY', 'https_proxy', 'HTTP_PROXY', 'http_proxy']) {
      final raw = env[key];
      if (raw == null || raw.trim().isEmpty) continue;
      final uri = Uri.tryParse(raw.trim());
      if (uri != null && uri.host.isNotEmpty && uri.port > 0) {
        final isSocks = uri.scheme.toLowerCase().startsWith('socks');
        return DetectedSystemProxy(
          mode: isSocks ? SshProxyMode.socks5 : SshProxyMode.http,
          host: uri.host,
          port: uri.port,
        );
      }
    }
    return null;
  }

  /// Checks whether a local proxy TCP port is reachable.
  static Future<bool> testProxyReachable(String host, int port) async {
    Socket? s;
    try {
      s = await Socket.connect(
        host.trim(),
        port,
        timeout: const Duration(seconds: 3),
      );
      return true;
    } catch (_) {
      return false;
    } finally {
      s?.destroy();
    }
  }
}

class _SocketHandshakeReader {
  _SocketHandshakeReader(Socket socket) {
    _sub = socket.listen(
      (chunk) {
        if (_controller != null) {
          if (!_controller!.isClosed) _controller!.add(chunk);
          return;
        }
        _buffer.addAll(chunk);
        _notifyWaiter();
      },
      onError: (Object error, StackTrace st) {
        if (_controller != null) {
          if (!_controller!.isClosed) _controller!.addError(error, st);
          return;
        }
        _error = error;
        _notifyWaiter();
      },
      onDone: () {
        if (_controller != null) {
          if (!_controller!.isClosed) _controller!.close();
          return;
        }
        _done = true;
        _notifyWaiter();
      },
      cancelOnError: false,
    );
  }

  late final StreamSubscription<Uint8List> _sub;
  final List<int> _buffer = <int>[];
  Completer<void>? _waiter;
  StreamController<Uint8List>? _controller;
  Object? _error;
  bool _done = false;

  void _notifyWaiter() {
    final w = _waiter;
    if (w != null && !w.isCompleted) {
      w.complete();
    }
  }

  Future<void> _waitMore(Duration timeout) async {
    if (_error != null) throw _error!;
    if (_done) throw const SocketException('代理连接在握手完成前被关闭');
    _waiter = Completer<void>();
    await _waiter!.future.timeout(timeout);
    _waiter = null;
    if (_error != null) throw _error!;
  }

  Future<Uint8List> readExact(int count, Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (_buffer.length < count) {
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('代理握手超时');
      }
      await _waitMore(remaining);
    }
    final out = Uint8List.fromList(_buffer.sublist(0, count));
    _buffer.removeRange(0, count);
    return out;
  }

  Future<Uint8List> readUntilCrLfCrLf(Duration timeout) async {
    final deadline = DateTime.now().add(timeout);
    while (true) {
      for (var i = 0; i <= _buffer.length - 4; i++) {
        if (_buffer[i] == 13 &&
            _buffer[i + 1] == 10 &&
            _buffer[i + 2] == 13 &&
            _buffer[i + 3] == 10) {
          final end = i + 4;
          final out = Uint8List.fromList(_buffer.sublist(0, end));
          _buffer.removeRange(0, end);
          return out;
        }
      }
      if (_buffer.length > 16384) {
        throw const SocketException('HTTP 代理响应头过大');
      }
      final remaining = deadline.difference(DateTime.now());
      if (remaining <= Duration.zero) {
        throw TimeoutException('HTTP 代理握手超时');
      }
      await _waitMore(remaining);
    }
  }

  (Stream<Uint8List>, StreamSubscription<Uint8List>) detachToStream() {
    final ctrl = StreamController<Uint8List>();
    _controller = ctrl;
    if (_buffer.isNotEmpty) {
      ctrl.add(Uint8List.fromList(_buffer));
      _buffer.clear();
    }
    if (_error != null) {
      ctrl.addError(_error!);
    }
    if (_done) {
      ctrl.close();
    }
    return (ctrl.stream, _sub);
  }

  Future<void> cancel() async {
    await _sub.cancel();
  }
}
