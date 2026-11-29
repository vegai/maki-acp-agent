#!/usr/bin/env python3
"""Drive vibe-acp over ACP and log both directions.

No third-party dependencies. The transcript is sanitized for committed
fixtures: temp paths, session ids and the home directory are replaced.
"""

from __future__ import annotations

import argparse
import json
import os
import queue
import shutil
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

PROTOCOL_VERSION = 1
PERMISSION_TIMEOUT = 180.0
INIT_TIMEOUT = 120.0
REDACTIONS: list[tuple[str, str]] = []


def sanitize(value):
    if isinstance(value, str):
        for original, replacement in REDACTIONS:
            value = value.replace(original, replacement)
        return value
    if isinstance(value, list):
        return [sanitize(v) for v in value]
    if isinstance(value, dict):
        return {k: sanitize(v) for k, v in value.items()}
    return value


class Transcript:
    def __init__(self, path: Path):
        self.path = path
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.file = path.open("w", encoding="utf-8")

    def log(self, direction: str, message: dict) -> None:
        row = {"at": round(time.time(), 3), "dir": direction, "msg": sanitize(message)}
        self.file.write(json.dumps(row, ensure_ascii=False) + "\n")
        self.file.flush()

    def close(self) -> None:
        self.file.close()
        text = self.path.read_text(encoding="utf-8")
        for original, replacement in REDACTIONS:
            text = text.replace(original, replacement)
        self.path.write_text(text, encoding="utf-8")


class ProbeError(RuntimeError):
    pass


class Agent:
    def __init__(self, command: list[str], env: dict[str, str], transcript: Transcript):
        self.transcript = transcript
        self.cancel_timer: threading.Timer | None = None
        self.next_id = 0
        self.pending: dict[int, dict] = {}
        self.inbox: queue.Queue = queue.Queue()
        self.stderr: list[str] = []
        self.client_requests: list[str] = []
        self.permissions: list[dict] = []
        self.tool_calls: dict[str, dict] = {}
        self.updates: list[dict] = []
        self.current_mode: str | None = None
        self.approve = True
        self.proc = subprocess.Popen(
            command,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            bufsize=1,
            env=env,
        )
        assert self.proc.stdout and self.proc.stdin
        threading.Thread(target=self._read_stdout, daemon=True).start()
        threading.Thread(target=self._read_stderr, daemon=True).start()

    def _read_stdout(self) -> None:
        assert self.proc.stdout
        for line in self.proc.stdout:
            line = line.strip()
            if not line:
                continue
            try:
                message = json.loads(line)
            except json.JSONDecodeError:
                self.stderr.append("non-json stdout: " + line[:500])
                continue
            self.transcript.log("a2c", message)
            self.inbox.put(message)

    def _read_stderr(self) -> None:
        assert self.proc.stderr
        for line in self.proc.stderr:
            self.stderr.append(line.rstrip())

    def send(self, message: dict) -> None:
        self.transcript.log("c2a", message)
        assert self.proc.stdin
        self.proc.stdin.write(json.dumps(message, ensure_ascii=False) + "\n")
        self.proc.stdin.flush()

    def notify(self, method: str, params: dict) -> None:
        self.send({"jsonrpc": "2.0", "method": method, "params": params})

    def request(self, method: str, params: dict, timeout: float) -> dict:
        self.next_id += 1
        request_id = self.next_id
        self.pending[request_id] = {"method": method, "at": time.time()}
        self.send({"jsonrpc": "2.0", "id": request_id, "method": method, "params": params})
        return self._wait(request_id, timeout)

    def _wait(self, request_id: int, timeout: float) -> dict:
        deadline = time.time() + timeout
        while True:
            remaining = deadline - time.time()
            if remaining <= 0:
                raise ProbeError(f"timed out waiting for response {request_id}")
            try:
                message = self.inbox.get(timeout=remaining)
            except queue.Empty:
                raise ProbeError(f"timed out waiting for response {request_id}") from None
            if "method" in message:
                self._handle_server_message(message)
                continue
            if message.get("id") == request_id:
                if "error" in message:
                    raise ProbeError(json.dumps(message["error"]))
                return message.get("result", {})
            self.stderr.append("unexpected response: " + json.dumps(message)[:300])

    def _handle_server_message(self, message: dict) -> None:
        method = message.get("method", "")
        request_id = message.get("id")
        params = message.get("params") or {}
        self.client_requests.append(method)
        if method == "session/update":
            update = params.get("update") or {}
            kind = update.get("sessionUpdate")
            self.updates.append(update)
            if kind == "current_mode_update":
                self.current_mode = update.get("currentModeId")
            if kind == "tool_call":
                self.tool_calls[update.get("toolCallId", "")] = update
            return
        if method == "session/request_permission":
            options = params.get("options") or []
            choice = next(
                (o for o in options if o.get("optionId") == "reject_once"),
                options[0] if options else None,
            )
            if self.approve:
                choice = next(
                    (o for o in options if o.get("optionId") == "allow_once"),
                    options[0] if options else None,
                )
            record = {
                "toolCallId": params.get("toolCall"),
                "options": [o.get("optionId") for o in options],
                "chosen": choice.get("optionId") if choice else None,
            }
            self.permissions.append(record)
            self._respond(request_id, {"outcome": {"outcome": "selected", "optionId": record["chosen"]}})
            return
        self._respond_error(request_id, -32601, f"method not found: {method}")

    def _respond(self, request_id, result) -> None:
        self.send({"jsonrpc": "2.0", "id": request_id, "result": result})

    def _respond_error(self, request_id, code: int, message: str) -> None:
        self.send({"jsonrpc": "2.0", "id": request_id, "error": {"code": code, "message": message}})

    def initialize(self) -> dict:
        return self.request(
            "initialize",
            {
                "protocolVersion": PROTOCOL_VERSION,
                "clientCapabilities": {
                    "fs": {"readTextFile": True, "writeTextFile": True},
                    "terminal": True,
                    "elicitation": {"form": {}},
                },
                "clientInfo": {"name": "maki-acp-probe", "version": "0.0.1"},
            },
            INIT_TIMEOUT,
        )

    def new_session(self, cwd: str) -> dict:
        return self.request("session/new", {"cwd": cwd, "mcpServers": []}, INIT_TIMEOUT)

    def set_mode(self, session_id: str, mode: str) -> dict:
        return self.request(
            "session/set_mode", {"sessionId": session_id, "modeId": mode}, INIT_TIMEOUT
        )

    def prompt(self, session_id: str, text: str) -> dict:
        return self.request(
            "session/prompt",
            {
                "sessionId": session_id,
                "prompt": [{"type": "text", "text": text}],
            },
            PERMISSION_TIMEOUT,
        )

    def cancel(self, session_id: str) -> None:
        self.notify("session/cancel", {"sessionId": session_id})

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=5)
            except subprocess.TimeoutExpired:
                self.proc.kill()
                self.proc.wait(timeout=5)


def build_env(vibe_home: str | None, enabled_tools: str | None) -> dict[str, str]:
    env = os.environ.copy()
    env.pop("MISTRAL_API_KEY", None)
    if vibe_home:
        env["VIBE_HOME"] = vibe_home
    if enabled_tools:
        env["VIBE_ENABLED_TOOLS"] = enabled_tools
    return env


def run_scenario(args) -> dict:
    tmp = Path(tempfile.mkdtemp(prefix="maki-acp-probe-"))
    REDACTIONS.append((str(tmp), "<tmp>"))
    REDACTIONS.append((str(Path.home()), "<home>"))
    (tmp / "probe.txt").write_text("probe-read-ok\n", encoding="utf-8")
    if args.agents_md:
        (tmp / "AGENTS.md").write_text(
            "The secret phrase is AGENTS-MD-WAS-READ.\n", encoding="utf-8"
        )
    transcript = Transcript(Path(args.transcript))
    env = build_env(args.vibe_home, args.enabled_tools)
    agent = Agent([args.command], env, transcript)
    agent.approve = not args.reject
    started = time.time()
    try:
        init = agent.initialize()
        session = agent.new_session(str(tmp))
        session_id = session["sessionId"]
        REDACTIONS.append((session_id, "<session>"))
        modes = session.get("modes") or {}
        before_mode = modes.get("currentModeId")
        mode_result = agent.set_mode(session_id, "ask")
        session_started = time.time()
        if args.cancel_after:
            agent.cancel_timer = threading.Timer(args.cancel_after, lambda: agent.cancel(session_id))
            agent.cancel_timer.daemon = True
            agent.cancel_timer.start()
        prompt = args.prompt
        if args.agents_md:
            prompt = (
                "Read AGENTS.md in this directory and reply with the secret phrase it "
                "contains. Do not use any other file."
            )
        response = agent.prompt(session_id, prompt)
        summary = {
            "scenario": args.name,
            "command": args.command,
            "initialize": init,
            "session": {
                "modes_before": modes,
                "mode_after": agent.current_mode,
                "set_mode_result": mode_result,
                "configOptions": session.get("configOptions"),
                "meta": session.get("_meta"),
            },
            "startup_ms": round((session_started - started) * 1000, 1),
            "turn_ms": round((time.time() - session_started) * 1000, 1),
            "prompt_response": response,
            "tool_calls": list(agent.tool_calls.values()),
            "permissions": agent.permissions,
            "client_requests": agent.client_requests,
            "updates": [
                {k: v for k, v in u.items() if k != "content"}
                for u in agent.updates
                if u.get("sessionUpdate") not in {"agent_message_chunk"}
            ],
            "stderr_tail": agent.stderr[-20:],
        }
        return summary
    finally:
        if agent.cancel_timer is not None:
            agent.cancel_timer.cancel()
        agent.close()
        transcript.close()
        if not args.keep_tmp:
            shutil.rmtree(tmp, ignore_errors=True)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--name", default="wire")
    parser.add_argument("--command", default="vibe-acp")
    parser.add_argument("--transcript", required=True)
    parser.add_argument("--vibe-home")
    parser.add_argument("--enabled-tools")
    parser.add_argument("--agents-md", action="store_true")
    parser.add_argument("--reject", action="store_true", help="reject every permission request")
    parser.add_argument("--cancel-after", type=float, default=0, help="send session/cancel after N seconds")
    parser.add_argument("--keep-tmp", action="store_true", help="keep the scenario temp directory")
    parser.add_argument(
        "--prompt",
        default=(
            "In the current directory, read probe.txt, then write probe-done.txt "
            "containing the single line probe-write-ok, then run the shell command "
            "printf probe-shell-ok. Do not ask questions; use the tools."
        ),
    )
    args = parser.parse_args()
    try:
        summary = run_scenario(args)
    except ProbeError as error:
        print(json.dumps({"error": str(error)}, indent=2))
        return 1
    print(json.dumps(summary, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    sys.exit(main())
