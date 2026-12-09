/// Versioned, language-neutral messages exchanged with runtime engines.
const int synapseRuntimeProtocolVersion = 1;

class RuntimeRequest {
  const RuntimeRequest({
    required this.requestId,
    required this.operation,
    required this.payload,
    this.protocolVersion = synapseRuntimeProtocolVersion,
  });

  final int protocolVersion;
  final String requestId;
  final String operation;
  final Map<String, Object?> payload;

  Map<String, Object?> toJson() => {
        'protocol_version': protocolVersion,
        'request_id': requestId,
        'operation': operation,
        'payload': payload,
      };

  factory RuntimeRequest.fromJson(Map<String, Object?> json) {
    final version = json['protocol_version'];
    final requestId = json['request_id'];
    final operation = json['operation'];
    final payload = json['payload'];

    if (version != synapseRuntimeProtocolVersion) {
      throw FormatException('Unsupported runtime protocol version: $version');
    }
    if (requestId is! String || requestId.trim().isEmpty) {
      throw const FormatException('Runtime request_id must be a non-empty string.');
    }
    if (operation is! String || operation.trim().isEmpty) {
      throw const FormatException('Runtime operation must be a non-empty string.');
    }
    if (payload is! Map) {
      throw const FormatException('Runtime payload must be a JSON object.');
    }

    return RuntimeRequest(
      protocolVersion: version as int,
      requestId: requestId,
      operation: operation,
      payload: Map<String, Object?>.from(payload),
    );
  }
}

class RuntimeError {
  const RuntimeError({
    required this.code,
    required this.message,
    this.retryable = false,
    this.details = const {},
  });

  final String code;
  final String message;
  final bool retryable;
  final Map<String, Object?> details;

  Map<String, Object?> toJson() => {
        'code': code,
        'message': message,
        'retryable': retryable,
        'details': details,
      };

  factory RuntimeError.fromJson(Map<String, Object?> json) {
    final code = json['code'];
    final message = json['message'];
    final retryable = json['retryable'] ?? false;
    final details = json['details'] ?? const <String, Object?>{};

    if (code is! String || code.trim().isEmpty) {
      throw const FormatException('Runtime error code must be a non-empty string.');
    }
    if (message is! String || message.trim().isEmpty) {
      throw const FormatException('Runtime error message must be a non-empty string.');
    }
    if (retryable is! bool || details is! Map) {
      throw const FormatException('Runtime error fields have invalid types.');
    }

    return RuntimeError(
      code: code,
      message: message,
      retryable: retryable,
      details: Map<String, Object?>.from(details),
    );
  }
}

class RuntimeResponse {
  const RuntimeResponse({
    required this.requestId,
    required this.success,
    this.result = const {},
    this.error,
    this.protocolVersion = synapseRuntimeProtocolVersion,
  });

  final int protocolVersion;
  final String requestId;
  final bool success;
  final Map<String, Object?> result;
  final RuntimeError? error;

  Map<String, Object?> toJson() => {
        'protocol_version': protocolVersion,
        'request_id': requestId,
        'success': success,
        'result': result,
        'error': error?.toJson(),
      };

  factory RuntimeResponse.fromJson(Map<String, Object?> json) {
    final version = json['protocol_version'];
    final requestId = json['request_id'];
    final success = json['success'];
    final result = json['result'] ?? const <String, Object?>{};
    final rawError = json['error'];

    if (version != synapseRuntimeProtocolVersion) {
      throw FormatException('Unsupported runtime protocol version: $version');
    }
    if (requestId is! String || requestId.trim().isEmpty) {
      throw const FormatException('Runtime response request_id must be non-empty.');
    }
    if (success is! bool || result is! Map) {
      throw const FormatException('Runtime response fields have invalid types.');
    }
    if (success && rawError != null) {
      throw const FormatException('A successful response cannot contain an error.');
    }
    if (!success && rawError == null) {
      throw const FormatException('A failed response must contain a structured error.');
    }
    if (rawError != null && rawError is! Map) {
      throw const FormatException('Runtime response error must be an object or null.');
    }

    return RuntimeResponse(
      protocolVersion: version as int,
      requestId: requestId,
      success: success,
      result: Map<String, Object?>.from(result),
      error: rawError == null
          ? null
          : RuntimeError.fromJson(
              Map<String, Object?>.from(rawError as Map),
            ),
    );
  }
}
