"""Authenticated loopback TCP host for the SYNAPSE research runtime.

The host is intended to run separately (for example, in Termux). It binds
only to 127.0.0.1 by default and requires a per-installation shared token.
"""
from __future__ import annotations

import hmac
import json
import socketserver
import threading
from typing import Any

from .runtime_adapter import MAX_MESSAGE_BYTES, ResearchSessionRuntimeAdapter

BRIDGE_PROTOCOL_VERSION = 1
MAX_HANDSHAKE_BYTES = 8 * 1024


class _RuntimeState:
    def __init__(self) -> None:
        self.adapter = ResearchSessionRuntimeAdapter()
        self.lock = threading.RLock()


class _Handler(socketserver.StreamRequestHandler):
    def handle(self) -> None:
        server = self.server
        token = server.bridge_token
        state = server.runtime_state

        handshake_line = self.rfile.readline(MAX_HANDSHAKE_BYTES + 1)
        if not handshake_line or len(handshake_line) > MAX_HANDSHAKE_BYTES:
            return
        try:
            handshake = json.loads(handshake_line.decode("utf-8"))
        except (UnicodeError, json.JSONDecodeError):
            return
        if (
            not isinstance(handshake, dict)
            or set(handshake) != {"bridge_protocol", "token"}
            or handshake.get("bridge_protocol") != BRIDGE_PROTOCOL_VERSION
            or not isinstance(handshake.get("token"), str)
            or not hmac.compare_digest(handshake["token"], token)
        ):
            self._write({"bridge_protocol": BRIDGE_PROTOCOL_VERSION, "available": False})
            return

        self._write({"bridge_protocol": BRIDGE_PROTOCOL_VERSION, "available": True})

        while True:
            line = self.rfile.readline(MAX_MESSAGE_BYTES + 2)
            if not line:
                return
            if len(line) > MAX_MESSAGE_BYTES + 1 or not line.endswith(b"\n"):
                self._write(ResearchSessionRuntimeAdapter._error(
                    "invalid_request",
                    "INVALID_REQUEST",
                    "request exceeds the 2 MiB line limit or is not newline terminated",
                ))
                return
            try:
                serialized = line[:-1].decode("utf-8")
                with state.lock:
                    response_json = state.adapter.handle_json(serialized)
                response_bytes = response_json.encode("utf-8")
                if len(response_bytes) > MAX_MESSAGE_BYTES:
                    response_bytes = json.dumps(
                        ResearchSessionRuntimeAdapter._error(
                            "response_too_large",
                            "RESPONSE_TOO_LARGE",
                            "runtime response exceeds the 2 MiB message limit",
                        ),
                        separators=(",", ":"),
                    ).encode("utf-8")
                self.wfile.write(response_bytes + b"\n")
                self.wfile.flush()
            except (UnicodeError, OSError):
                return

    def _write(self, payload: dict[str, Any]) -> None:
        try:
            self.wfile.write(
                json.dumps(payload, separators=(",", ":")).encode("utf-8") + b"\n"
            )
            self.wfile.flush()
        except OSError:
            pass


class _LoopbackServer(socketserver.ThreadingTCPServer):
    allow_reuse_address = True
    daemon_threads = True
    block_on_close = False

    def __init__(self, address, handler, *, bridge_token: str) -> None:
        self.bridge_token = bridge_token
        self.runtime_state = _RuntimeState()
        super().__init__(address, handler)


def serve_tcp(
    *,
    host: str = "127.0.0.1",
    port: int = 8765,
    token: str,
) -> None:
    """Serve authenticated JSON-lines requests; never expose beyond loopback."""
    if host != "127.0.0.1":
        raise ValueError("TCP bridge must bind to 127.0.0.1 only")
    if not isinstance(port, int) or isinstance(port, bool) or not 1 <= port <= 65535:
        raise ValueError("TCP bridge port must be between 1 and 65535")
    if not isinstance(token, str) or len(token) < 32 or len(token) > 256:
        raise ValueError("bridge token must contain between 32 and 256 characters")

    with _LoopbackServer((host, port), _Handler, bridge_token=token) as server:
        server.serve_forever(poll_interval=0.5)
