import 'dart:collection';
import 'dart:convert';

import 'runtime_message.dart';

/// Enforces conservative JSON payload limits at the Dart/runtime boundary.
class RuntimePayloadValidator {
  const RuntimePayloadValidator({
    this.maxEncodedBytes = 2 * 1024 * 1024,
    this.maxDepth = 16,
    this.maxNodes = 4096,
    this.maxStringLength = 1024 * 1024,
  });

  final int maxEncodedBytes;
  final int maxDepth;
  final int maxNodes;
  final int maxStringLength;

  String? validateRequest(RuntimeRequest request) {
    if (request.protocolVersion != synapseRuntimeProtocolVersion) {
      return 'Unsupported protocol version.';
    }
    if (request.requestId.trim().isEmpty || request.requestId.length > 256) {
      return 'Request ID must contain 1 to 256 characters.';
    }
    if (request.operation.trim().isEmpty || request.operation.length > 128) {
      return 'Operation must contain 1 to 128 characters.';
    }
    return _validateEnvelope(request.toJson());
  }

  String? validateResponse(RuntimeResponse response) {
    if (response.protocolVersion != synapseRuntimeProtocolVersion) {
      return 'Unsupported response protocol version.';
    }
    if (response.requestId.trim().isEmpty || response.requestId.length > 256) {
      return 'Response request ID must contain 1 to 256 characters.';
    }
    if (response.success == (response.error != null)) {
      return 'Response success and error fields are inconsistent.';
    }
    return _validateEnvelope(response.toJson());
  }

  String? _validateEnvelope(Object? value) {
    final active = HashSet<Object>.identity();
    var nodes = 0;

    String? visit(Object? current, int depth) {
      nodes++;
      if (nodes > maxNodes) return 'Payload contains too many values.';
      if (depth > maxDepth) return 'Payload nesting exceeds the depth limit.';

      if (current == null || current is bool || current is int) return null;
      if (current is double) {
        return current.isFinite ? null : 'Payload contains a non-finite number.';
      }
      if (current is String) {
        return current.length <= maxStringLength
            ? null
            : 'Payload contains an oversized string.';
      }
      if (current is List) {
        if (!active.add(current)) return 'Payload contains a cyclic list.';
        for (final item in current) {
          final issue = visit(item, depth + 1);
          if (issue != null) {
            active.remove(current);
            return issue;
          }
        }
        active.remove(current);
        return null;
      }
      if (current is Map) {
        if (!active.add(current)) return 'Payload contains a cyclic object.';
        for (final entry in current.entries) {
          if (entry.key is! String) {
            active.remove(current);
            return 'Payload object keys must be strings.';
          }
          final key = entry.key as String;
          if (key.length > maxStringLength) {
            active.remove(current);
            return 'Payload contains an oversized object key.';
          }
          final issue = visit(entry.value, depth + 1);
          if (issue != null) {
            active.remove(current);
            return issue;
          }
        }
        active.remove(current);
        return null;
      }
      return 'Payload contains an unsupported value type.';
    }

    final issue = visit(value, 0);
    if (issue != null) return issue;

    try {
      final encodedSize = utf8.encode(jsonEncode(value)).length;
      if (encodedSize > maxEncodedBytes) {
        return 'Encoded message exceeds the $maxEncodedBytes-byte limit.';
      }
    } catch (_) {
      return 'Message cannot be encoded as JSON.';
    }
    return null;
  }
}
