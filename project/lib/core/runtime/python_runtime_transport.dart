import 'dart:async';

/// Host-provided byte/text channel to a separately managed Python engine.
///
/// Implementations may use an approved platform channel, local socket, or
/// another verified mechanism. This interface deliberately selects none.
abstract interface class PythonRuntimeTransport {
  Future<void> open();

  /// Sends exactly one JSON request and returns exactly one JSON response.
  ///
  /// Implementations must preserve message boundaries and must not log
  /// research payloads or credentials.
  Future<String> exchange(String requestJson);

  Future<void> close();
}
