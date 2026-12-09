"""JSON-lines host for the SYNAPSE research runtime adapter.

This is a portable process boundary for development and future embedding.
The Android application does not launch this host in the current CodeAssist
build; a verified native transport is still required.
"""
from __future__ import annotations

import sys
from typing import TextIO

from .runtime_adapter import MAX_MESSAGE_BYTES, ResearchSessionRuntimeAdapter


def serve(
    input_stream: TextIO = sys.stdin,
    output_stream: TextIO = sys.stdout,
    *,
    adapter: ResearchSessionRuntimeAdapter | None = None,
) -> None:
    """Handle one JSON request per input line and emit one response per line."""
    runtime = adapter or ResearchSessionRuntimeAdapter()
    for line in input_stream:
        if not line.strip():
            continue
        if len(line.encode("utf-8")) > MAX_MESSAGE_BYTES:
            response = ResearchSessionRuntimeAdapter._error(
                "invalid_request",
                "INVALID_REQUEST",
                "request exceeds the 2 MiB message limit",
            )
        else:
            response = runtime.handle_json(line.strip())
        output_stream.write(response + "\n")
        output_stream.flush()


def main() -> None:
    serve()


if __name__ == "__main__":
    main()
