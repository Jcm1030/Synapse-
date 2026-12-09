package com.synapse.research;

import java.util.HashMap;
import java.util.Map;

import io.flutter.embedding.android.FlutterActivity;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Registers SYNAPSE's Python-runtime boundary.
 *
 * The handshake is real, but this build deliberately reports Python as
 * unavailable until an embedded interpreter is packaged and initialized.
 */
public class MainActivity extends FlutterActivity {
    private static final String CHANNEL = "synapse/python_runtime";
    private static final int PROTOCOL_VERSION = 1;
    private static final String UNAVAILABLE_CODE = "PYTHON_RUNTIME_UNAVAILABLE";
    private static final String UNAVAILABLE_MESSAGE =
            "The Python interpreter is not packaged in this app build.";

    @Override
    public void configureFlutterEngine(FlutterEngine flutterEngine) {
        super.configureFlutterEngine(flutterEngine);

        new MethodChannel(
                flutterEngine.getDartExecutor().getBinaryMessenger(),
                CHANNEL
        ).setMethodCallHandler(this::handlePythonRuntimeCall);
    }

    private void handlePythonRuntimeCall(MethodCall call, MethodChannel.Result result) {
        switch (call.method) {
            case "probe":
                Map<String, Object> capabilities = new HashMap<>();
                capabilities.put("protocol_version", PROTOCOL_VERSION);
                capabilities.put("available", false);
                capabilities.put("engine", "python");
                capabilities.put("reason", "runtime_not_packaged");
                result.success(capabilities);
                return;

            case "open":
                result.error(UNAVAILABLE_CODE, UNAVAILABLE_MESSAGE, null);
                return;

            case "exchange":
                Object arguments = call.arguments;
                if (!(arguments instanceof Map)
                        || !(((Map<?, ?>) arguments).get("request_json") instanceof String)) {
                    result.error("INVALID_ARGUMENT", "exchange requires a string request_json.", null);
                    return;
                }
                result.error(UNAVAILABLE_CODE, UNAVAILABLE_MESSAGE, null);
                return;

            case "close":
                // Idempotent: there is no interpreter session in this build.
                result.success(null);
                return;

            default:
                result.notImplemented();
        }
    }
}
