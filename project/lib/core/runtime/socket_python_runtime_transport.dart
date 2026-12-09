import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'python_runtime_transport.dart';

/// Authenticated JSON-lines connection to a separately running local Python
/// host (for example, SYNAPSE's Termux host).
///
/// This transport does not start Python. The host must already be running and
/// must bind to loopback. The caller supplies the shared token at runtime;
/// this class never persists or logs it.
class SocketPythonRuntimeTransport implements PythonRuntimeTransport {
  SocketPythonRuntimeTransport({
    required this.token,
    this.host = '127.0.0.1',
    this.port = 8765,
    this.connectTimeout = const Duration(seconds: 3),
    this.exchangeTimeout = const Duration(seconds: 30),
  }) {
    if (host != '127.0.0.1') {
      throw ArgumentError.value(host, 'host', 'Only loopback is supported.');
    }
    if (port < 1 || port > 65535) {
      throw RangeError.range(port, 1, 65535, 'port');
    }
    if (token.length < 32 || token.length > 256) {
      throw ArgumentError.value(
        token.length,
        'token',
        'Token must contain between 32 and 256 characters.',
      );
    }
  }

  static const int protocolVersion = 1;
  static const int maximumMessageBytes = 2 * 1024 * 1024;

  final String token;
  final String host;
  final int port;
  final Duration connectTimeout;
  final Duration exchangeTimeout;

  Socket? _socket;
  StreamIterator<String>? _lines;

  @override
  Future<void> open() async {
    if (_socket != null) return;

    Socket? socket;
    StreamIterator<String>? lines;
    try {
      socket = await Socket.connect(host, port).timeout(connectTimeout);
      lines = StreamIterator<String>(
        socket
            .cast<List<int>>()
            .transform(utf8.decoder)
            .transform(const LineSplitter()),
      );

      final handshake = jsonEncode({
        'bridge_protocol': protocolVersion,
        'token': token,
      });
      if (utf8.encode(handshake).length > 8 * 1024) {
        throw const FormatException('Bridge handshake exceeds its size limit.');
      }
      socket.write('$handshake\n');
      await socket.flush();

      if (!await lines.moveNext().timeout(connectTimeout)) {
        throw const FormatException('Python bridge closed during handshake.');
      }
      final decoded = jsonDecode(lines.current);
      if (decoded is! Map ||
          decoded['bridge_protocol'] != protocolVersion ||
          decoded['available'] != true) {
        throw const PythonBridgeUnavailableException(
          'bridge_authentication_or_protocol_failed',
        );
      }

      _socket = socket;
      _lines = lines;
    } catch (_) {
      await lines?.cancel();
      socket?.destroy();
      rethrow;
    }
  }

  @override
  Future<String> exchange(String requestJson) async {
    final socket = _socket;
    final lines = _lines;
    if (socket == null || lines == null) {
      throw StateError('Python socket transport is not open.');
    }
    if (utf8.encode(requestJson).length > maximumMessageBytes) {
      throw const FormatException('Python runtime request exceeds 2 MiB.');
    }

    try {
      socket.write('$requestJson\n');
      await socket.flush().timeout(exchangeTimeout);
      if (!await lines.moveNext().timeout(exchangeTimeout)) {
        throw const FormatException('Python bridge closed before responding.');
      }
      final response = lines.current;
      if (utf8.encode(response).length > maximumMessageBytes) {
        throw const FormatException('Python runtime response exceeds 2 MiB.');
      }
      return response;
    } catch (_) {
      await close();
      rethrow;
    }
  }

  @override
  Future<void> close() async {
    final lines = _lines;
    final socket = _socket;
    _lines = null;
    _socket = null;
    await lines?.cancel();
    await socket?.close();
  }
}

/// Explicitly distinguishes a rejected bridge handshake.
class PythonBridgeUnavailableException implements Exception {
  const PythonBridgeUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'Python runtime unavailable: $reason';
}
