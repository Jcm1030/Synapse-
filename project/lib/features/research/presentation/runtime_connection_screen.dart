import 'package:flutter/material.dart';

import '../../../core/runtime/synapse_runtime_service.dart';

/// User-controlled connection to a separately launched Termux Python host.
class RuntimeConnectionScreen extends StatefulWidget {
  const RuntimeConnectionScreen({super.key});

  @override
  State<RuntimeConnectionScreen> createState() =>
      _RuntimeConnectionScreenState();
}

class _RuntimeConnectionScreenState extends State<RuntimeConnectionScreen> {
  final TextEditingController _tokenController = TextEditingController();
  final TextEditingController _portController = TextEditingController(
    text: '8765',
  );
  final SynapseRuntimeService _runtime = SynapseRuntimeService.instance;
  bool _connecting = false;
  String? _error;
  String _statusMessage = 'Not connected';

  bool get _connected => _runtime.isReady;

  @override
  void dispose() {
    _tokenController.dispose();
    _portController.dispose();
    // The app-scoped runtime remains connected when this screen closes.
    super.dispose();
  }

  Future<void> _connect() async {
    if (_connecting || _connected) return;

    final token = _tokenController.text.trim();
    final port = int.tryParse(_portController.text.trim());

    if (token.length < 32 || token.length > 256) {
      setState(() {
        _error = 'Enter the 32–256 character token printed by the Python host.';
      });
      return;
    }
    if (port == null || port < 1 || port > 65535) {
      setState(() {
        _error = 'Enter a valid port between 1 and 65535.';
      });
      return;
    }

    setState(() {
      _connecting = true;
      _error = null;
      _statusMessage = 'Connecting to 127.0.0.1:$port…';
    });

    try {
      await _runtime.connect(token: token, port: port);
      if (!mounted) return;
      setState(() {
        _statusMessage = _runtime.statusMessage;
        _error = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = _connectionMessage(error);
        _statusMessage = _runtime.statusMessage;
      });
    } finally {
      if (mounted) {
        setState(() => _connecting = false);
      }
    }
  }

  Future<void> _disconnect() async {
    if (!_runtime.isReady || _connecting) return;

    setState(() {
      _connecting = true;
      _error = null;
      _statusMessage = 'Disconnecting…';
    });

    try {
      await _runtime.disconnect();
      if (!mounted) return;
      setState(() {
        _statusMessage = _runtime.statusMessage;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = 'Disconnect failed: $error';
        _statusMessage = 'Connection needs attention';
      });
    } finally {
      if (mounted) {
        setState(() => _connecting = false);
      }
    }
  }

  String _connectionMessage(Object error) {
    final message = error.toString();
    if (message.contains('Connection refused') ||
        message.contains('SocketException')) {
      return 'Cannot reach the Python host. Start it in Termux and keep it running.';
    }
    if (message.contains('TimeoutException')) {
      return 'The host did not respond in time. Check that it is running on the selected port.';
    }
    if (message.contains('bridge_authentication_or_protocol_failed')) {
      return 'Authentication or protocol check failed. Verify the token and host version.';
    }
    return 'Could not connect: $message';
  }

  @override
  Widget build(BuildContext context) {
    final connected = _connected;

    return Scaffold(
      appBar: AppBar(title: const Text('Python Runtime Connection')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: const Color(0xFF141E1B),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: const Color(0xFF263630)),
              ),
              child: Row(
                children: [
                  Icon(
                    connected ? Icons.check_circle : Icons.circle_outlined,
                    color: connected
                        ? const Color(0xFF83DCC0)
                        : const Color(0xFFE5B879),
                    size: 26,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'RUNTIME STATUS',
                          style: TextStyle(
                            color: Color(0xFF8FA69D),
                            fontSize: 10,
                            letterSpacing: 1.3,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          _connected ? _runtime.statusMessage : _statusMessage,
                          style: const TextStyle(color: Colors.white),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            const Text(
              'LOCAL PYTHON HOST',
              style: TextStyle(
                color: Color(0xFFB8D0C5),
                fontSize: 11,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.5,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Start the SYNAPSE Python host separately in Termux. '
              'The app connects to loopback only; it does not launch Python.',
              style: TextStyle(color: Color(0xFF87988F), fontSize: 12),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _portController,
              enabled: !connected && !_connecting,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Port',
                hintText: '8765',
                prefixIcon: Icon(Icons.settings_ethernet),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _tokenController,
              enabled: !connected && !_connecting,
              obscureText: true,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Bridge authentication token',
                hintText: 'Paste token from Termux',
                prefixIcon: Icon(Icons.key_outlined),
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'The token is held only in this screen’s memory and is not saved.',
              style: TextStyle(color: Color(0xFF71847B), fontSize: 10),
            ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: const Color(0xFF321C1C),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFF704040)),
                ),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: Color(0xFFFFB8A8),
                    fontSize: 12,
                  ),
                ),
              ),
            ],
            const SizedBox(height: 22),
            FilledButton.icon(
              onPressed: _connecting
                  ? null
                  : connected
                  ? _disconnect
                  : _connect,
              icon: _connecting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(connected ? Icons.link_off : Icons.link),
              label: Text(
                _connecting
                    ? 'Please wait…'
                    : connected
                    ? 'Disconnect'
                    : 'Connect to Python',
              ),
            ),
            const SizedBox(height: 18),
            const Divider(color: Color(0xFF263630)),
            const SizedBox(height: 10),
            const Text(
              'SECURITY',
              style: TextStyle(
                color: Color(0xFFB8D0C5),
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 1.3,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              '• Loopback address: 127.0.0.1\n'
              '• Authenticated bridge handshake\n'
              '• Version 1 protocol\n'
              '• Requests and responses limited to 2 MiB',
              style: TextStyle(
                color: Color(0xFF87988F),
                fontSize: 11,
                height: 1.7,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
