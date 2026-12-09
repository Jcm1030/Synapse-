import 'dart:async';
import 'dart:convert';

import 'python_runtime_transport.dart';
import 'runtime_message.dart';
import 'runtime_status.dart';
import 'synapse_runtime.dart';

/// Adapts a host-supplied transport to the common SYNAPSE runtime contract.
///
/// This is an integration adapter, not a Python interpreter. It becomes
/// executable only when the host injects a working transport implementation.
class TransportedPythonRuntime implements SynapseRuntime {
  TransportedPythonRuntime({
    required this.transport,
    this.id = 'python_research',
  });

  final PythonRuntimeTransport transport;
  final String id;

  RuntimeStatus _status = RuntimeStatus.unavailable;
  Future<void> _queue = Future<void>.value();

  @override
  String get runtimeId => id;

  @override
  RuntimeStatus get status => _status;

  @override
  Future<void> initialize() async {
    if (_status == RuntimeStatus.ready) return;
    if (_status == RuntimeStatus.starting || _status == RuntimeStatus.busy) {
      throw StateError('Python runtime is already changing state.');
    }
    _status = RuntimeStatus.starting;
    try {
      await transport.open();
      _status = RuntimeStatus.ready;
    } catch (_) {
      _status = RuntimeStatus.failed;
      rethrow;
    }
  }

  @override
  Future<RuntimeResponse> execute(RuntimeRequest request) {
    if (_status != RuntimeStatus.ready) {
      return Future<RuntimeResponse>.error(
        StateError('Python runtime is not ready.'),
      );
    }

    final operation = _queue.then((_) async {
      if (_status != RuntimeStatus.ready) {
        throw StateError('Python runtime stopped before the request ran.');
      }
      _status = RuntimeStatus.busy;
      try {
        final requestJson = jsonEncode(request.toJson());
        if (utf8.encode(requestJson).length > 2 * 1024 * 1024) {
          throw const FormatException('Python runtime request exceeds 2 MiB.');
        }
        final responseJson = await transport.exchange(requestJson);
        if (utf8.encode(responseJson).length > 2 * 1024 * 1024) {
          throw const FormatException('Python runtime response exceeds 2 MiB.');
        }
        final decoded = jsonDecode(responseJson);
        if (decoded is! Map) {
          throw const FormatException('Python runtime response must be a JSON object.');
        }
        return RuntimeResponse.fromJson(
          Map<String, Object?>.from(decoded),
        );
      } finally {
        if (_status != RuntimeStatus.failed) {
          _status = RuntimeStatus.ready;
        }
      }
    });

    _queue = operation.then<void>((_) {}, onError: (_) {});
    return operation;
  }

  @override
  Future<void> shutdown() async {
    if (_status == RuntimeStatus.unavailable) return;
    await _queue;
    try {
      await transport.close();
      _status = RuntimeStatus.unavailable;
    } catch (_) {
      _status = RuntimeStatus.failed;
      rethrow;
    }
  }
}
