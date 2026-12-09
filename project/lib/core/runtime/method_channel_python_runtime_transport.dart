import 'package:flutter/services.dart';

import 'python_runtime_transport.dart';

/// Flutter platform-channel transport for the Android Python host.
///
/// The native probe is authoritative. This transport refuses to open unless
/// the host reports the matching protocol and an available Python engine.
class MethodChannelPythonRuntimeTransport implements PythonRuntimeTransport {
  MethodChannelPythonRuntimeTransport({
    MethodChannel? channel,
  }) : _channel = channel ?? const MethodChannel('synapse/python_runtime');

  final MethodChannel _channel;
  bool _opened = false;

  @override
  Future<void> open() async {
    if (_opened) return;

    final capabilities =
        await _channel.invokeMapMethod<Object?, Object?>('probe');
    if (capabilities == null ||
        capabilities['protocol_version'] != 1 ||
        capabilities['engine'] != 'python' ||
        capabilities['available'] != true) {
      final reason = capabilities?['reason']?.toString() ??
          'invalid_or_missing_handshake';
      throw PythonRuntimeUnavailableException(reason);
    }

    await _channel.invokeMethod<void>('open');
    _opened = true;
  }

  @override
  Future<String> exchange(String requestJson) async {
    if (!_opened) {
      throw StateError('Python platform transport is not open.');
    }
    final response = await _channel.invokeMethod<String>(
      'exchange',
      <String, Object?>{'request_json': requestJson},
    );
    if (response == null) {
      throw const FormatException(
        'Native Python host returned an empty response.',
      );
    }
    return response;
  }

  @override
  Future<void> close() async {
    if (!_opened) return;
    try {
      await _channel.invokeMethod<void>('close');
    } finally {
      _opened = false;
    }
  }
}

/// Explicitly distinguishes an absent Python engine from protocol failures.
class PythonRuntimeUnavailableException implements Exception {
  const PythonRuntimeUnavailableException(this.reason);

  final String reason;

  @override
  String toString() => 'Python runtime unavailable: $reason';
}
