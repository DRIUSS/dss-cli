#!/usr/bin/env python3
"""Host-side bridge daemon for Antigravity (agy).

Listens on a local Unix domain socket and executes non-interactive turns
via the host's authenticated `agy` binary, consuming Google AI Ultra subscription
quotas without exposing host session credentials or D-Bus into the container.
"""

from __future__ import annotations

import argparse
import json
import os
import signal
import socket
import subprocess
import sys
import threading
from pathlib import Path


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Antigravity host bridge daemon.")
    parser.add_argument(
        "--socket",
        default=".run/agy.sock",
        help="Path to the Unix domain socket (default: .run/agy.sock).",
    )
    parser.add_argument(
        "--agy-bin",
        default=os.environ.get("AGY_BIN", "agy"),
        help="Path to the agy binary (default: 'agy' from PATH).",
    )
    return parser.parse_args()


def handle_client(
    conn: socket.socket,
    agy_bin: str,
) -> None:
    try:
        raw = b""
        while True:
            chunk = conn.recv(65536)
            if not chunk:
                break
            raw += chunk
            if len(raw) > 16 * 1024 * 1024:
                raise ValueError("Payload exceeds 16MB limit")

        if not raw:
            return

        req = json.loads(raw.decode("utf-8"))
        prompt = req.get("prompt", "")
        model = req.get("model", "gemini-4-neon-medium")
        workdir = req.get("workdir") or os.getcwd()
        timeout = int(req.get("timeout") or 600)

        cmd = [agy_bin, "-p", prompt, "--model", model, "--output-format", "text"]

        try:
            proc = subprocess.run(
                cmd,
                cwd=workdir if os.path.isdir(workdir) else None,
                capture_output=True,
                text=True,
                timeout=timeout,
            )
            resp = {
                "stdout": proc.stdout,
                "stderr": proc.stderr,
                "rc": proc.returncode,
            }
        except subprocess.TimeoutExpired:
            resp = {
                "stdout": "",
                "stderr": f"agy: invocation timed out after {timeout}s\n",
                "rc": 124,
            }
        except FileNotFoundError:
            resp = {
                "stdout": "",
                "stderr": f"agy: binary '{agy_bin}' not found on host\n",
                "rc": 127,
            }
        except Exception as exc:
            resp = {
                "stdout": "",
                "stderr": f"agy bridge error: {exc}\n",
                "rc": 1,
            }

        conn.sendall(json.dumps(resp).encode("utf-8"))
    except Exception as exc:
        err_resp = {"stdout": "", "stderr": f"bridge handler exception: {exc}\n", "rc": 1}
        try:
            conn.sendall(json.dumps(err_resp).encode("utf-8"))
        except OSError:
            pass
    finally:
        try:
            conn.close()
        except OSError:
            pass


def main() -> int:
    args = parse_args()
    sock_path = Path(args.socket).resolve()
    sock_path.parent.mkdir(parents=True, exist_ok=True)

    if sock_path.exists():
        try:
            sock_path.unlink()
        except OSError as exc:
            print(f"agy-bridge: cannot remove stale socket: {exc}", file=sys.stderr)
            return 1

    server = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    server.bind(str(sock_path))
    # Allow read/write by container user (matching HUID/HGID)
    os.chmod(str(sock_path), 0o666)
    server.listen(16)

    stop_event = threading.Event()

    def signal_handler(signum, frame):
        stop_event.set()
        try:
            server.close()
        except OSError:
            pass
        if sock_path.exists():
            sock_path.unlink(missing_ok=True)
        sys.exit(0)

    signal.signal(signal.SIGINT, signal_handler)
    signal.signal(signal.SIGTERM, signal_handler)

    print(f"agy-bridge: listening on {sock_path}", file=sys.stderr)

    while not stop_event.is_set():
        try:
            conn, _ = server.accept()
            t = threading.Thread(
                target=handle_client,
                args=(conn, args.agy_bin),
                daemon=True,
            )
            t.start()
        except OSError:
            break

    if sock_path.exists():
        sock_path.unlink(missing_ok=True)
    return 0


if __name__ == "__main__":
    sys.exit(main())
