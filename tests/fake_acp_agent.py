#!/usr/bin/env python3
"""Minimal ACP agent for transport tests. Newline-delimited JSON-RPC."""

import json
import sys


def send(message):
    sys.stdout.write(json.dumps(message) + "\n")
    sys.stdout.flush()


def update(session_id, value):
    send(
        {
            "jsonrpc": "2.0",
            "method": "session/update",
            "params": {"sessionId": session_id, "update": value},
        }
    )


session_id = "fake-session"
for line in sys.stdin:
    message = json.loads(line)
    method = message.get("method")
    request_id = message.get("id")
    if method == "initialize":
        result = {"protocolVersion": 1, "agentCapabilities": {}, "authMethods": []}
    elif method == "session/new":
        result = {"sessionId": session_id}
    elif method == "session/set_mode":
        result = {}
    elif method == "session/prompt":
        update(session_id, {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "fake "}})
        update(session_id, {"sessionUpdate": "agent_message_chunk", "content": {"type": "text", "text": "reply"}})
        result = {"stopReason": "end_turn", "usage": {"totalTokens": 3}}
    else:
        send({"jsonrpc": "2.0", "id": request_id, "error": {"code": -32601, "message": "method not found"}})
        continue
    send({"jsonrpc": "2.0", "id": request_id, "result": result})
