"""Run the SYNAPSE research engine over stdio or authenticated loopback TCP."""
from __future__ import annotations

import argparse
import os
import secrets
import sys

from .stdio_host import main as stdio_main
from .tcp_host import serve_tcp


def main() -> None:
    parser = argparse.ArgumentParser(description="SYNAPSE research runtime host")
    parser.add_argument(
        "--tcp",
        action="store_true",
        help="serve authenticated JSON-lines requests on loopback TCP",
    )
    parser.add_argument("--host", default="127.0.0.1")
    parser.add_argument("--port", type=int, default=8765)
    args = parser.parse_args()

    if not args.tcp:
        stdio_main()
        return

    token = os.environ.get("SYNAPSE_BRIDGE_TOKEN", "")
    if not token:
        token = secrets.token_urlsafe(32)
        print(
            "SYNAPSE_BRIDGE_TOKEN=" + token,
            file=sys.stderr,
            flush=True,
        )
    serve_tcp(host=args.host, port=args.port, token=token)


if __name__ == "__main__":
    main()
