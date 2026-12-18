"""Live ShiftFree client for local MCP hosts and bots."""
import argparse
import base64
import getpass
import ipaddress
import json
import os
import socket
import sys
import tempfile
from pathlib import Path

VERSION = "2025-06-18"
PORT = 48732
PAIRING = Path.home() / ".shiftfree-session"


def tool(name, description, **properties):
    read = name in ("jobs", "clock_status", "next_shift", "shifts_on")
    return {
        "name": name, "description": description,
        "inputSchema": {"type": "object", "properties": properties,
                        "required": list(properties), "additionalProperties": False},
        "annotations": {"readOnlyHint": read, "openWorldHint": False,
                        "destructiveHint": name in ("edit_shift", "clock_out")},
    }


ID = {"type": "string", "format": "uuid"}
TIME = {"type": "string", "format": "date-time",
        "description": "Use seconds and Z or explicit offset, e.g. 2027-01-05T09:00:00-05:00"}
HOURS = dict(start=TIME, end=TIME, breakMinutes={"type": "integer", "minimum": 0, "maximum": 10080})
TOOLS = [
    tool("jobs", "List jobs with IDs and time zones."),
    tool("clock_status", "Check the live timer, start and break status."),
    tool("next_shift", "Get the first ongoing or upcoming shift."),
    tool("shifts_on", "List shifts overlapping a date in the phone's time zone.",
         date={"type": "string", "format": "date"}),
    tool("add_shift", "Request a new shift. Requires approval on the phone.", jobID=ID, **HOURS),
    tool("edit_shift", "Request new hours and unpaid break for an unclocked shift. "
         "Read the shift first. Preserve unchanged values. Requires phone approval.", shiftID=ID, **HOURS),
    tool("clock_in", "Request clock-in at phone request time. Requires phone approval.", jobID=ID),
    tool("clock_out", "Request clock-out at phone request time, matching a plan if applicable. "
         "Requires phone approval."),
]


def parse_pairing(text):
    address, code = text.split()
    host = ipaddress.IPv4Address(address)
    key = base64.b64decode(code, validate=True)
    if len(key) != 32 or not host.is_private or host.is_multicast or host.is_unspecified:
        raise ValueError("Invalid pairing")
    return str(host), key


def pair(path):
    if not sys.stdin.isatty():
        raise ValueError("Use an interactive terminal to pair")
    text = getpass.getpass("ShiftFree session code (IP and key): ").strip()
    parse_pairing(text)
    with tempfile.NamedTemporaryFile(dir=path.parent, mode="w", delete=False) as temp:
        temp.write(text)
    os.replace(temp.name, path)


def receive(sock, count):
    chunks = bytearray()
    while len(chunks) < count:
        chunk = sock.recv(count - len(chunks))
        if not chunk:
            raise ConnectionError
        chunks.extend(chunk)
    return bytes(chunks)


def exchange(host, key, request):
    from cryptography.hazmat.primitives.ciphers.aead import AESGCM
    cipher = AESGCM(key)
    with socket.create_connection((host, PORT), timeout=5) as sock:
        challenge = receive(sock, 16)
        nonce = os.urandom(12)
        packet = nonce + cipher.encrypt(nonce, request, challenge + b"\x00")
        if len(packet) > 8192:
            raise ValueError
        sock.sendall(len(packet).to_bytes(4, "big") + packet)
        sock.settimeout(55)
        response = bytearray()
        while True:
            chunk = sock.recv(65536)
            if not chunk:
                break
            response.extend(chunk)
            if len(response) > 32_000_000:
                raise ValueError
        if len(response) < 28:
            raise ConnectionError
        return json.loads(cipher.decrypt(bytes(response[:12]), bytes(response[12:]), challenge + nonce + b"\x01"))


def invoke(path, name, args):
    schema = next((t["inputSchema"] for t in TOOLS if t["name"] == name), None)
    if not schema or not isinstance(args, dict) or set(args) != set(schema["required"]):
        return {"error": "Check tool name and required arguments."}
    for field, spec in schema["properties"].items():
        if spec["type"] == "integer":
            if type(args[field]) is not int or not 0 <= args[field] <= spec["maximum"]:
                return {"error": "Invalid break minutes."}
        elif not isinstance(args[field], str):
            return {"error": "Expected a string."}
    try:
        from cryptography.exceptions import InvalidTag
    except ImportError:
        return {"error": "Install cryptography in the client Python environment."}
    try:
        if path.stat().st_mode & 0o077:
            return {"error": "Pairing file is accessible to other users. Pair again."}
        host, key = parse_pairing(path.read_text())
        request = json.dumps({"name": name, "arguments": args}).encode()
        return exchange(host, key, request)
    except (InvalidTag, OSError, ValueError, RecursionError):
        return {"error": "No verified response. Check the session and pairing. "
                         "Check live state before retrying any change."}


def respond(path, line):
    try:
        request = json.loads(line)
    except (ValueError, RecursionError):
        return {"jsonrpc": "2.0", "id": None, "error": {"code": -32700, "message": "Parse error"}}
    response = {"jsonrpc": "2.0", "id": None}

    def error(code, message):
        return {**response, "error": {"code": code, "message": message}}

    if (not isinstance(request, dict) or request.get("jsonrpc") != "2.0"
            or not isinstance(request.get("method"), str)):
        return error(-32600, "Invalid request")
    if "id" not in request:
        return None
    if type(request["id"]) not in (str, int):
        return error(-32600, "Invalid request")
    response["id"] = request["id"]
    method, params = request["method"], request.get("params", {})
    if not isinstance(params, dict):
        return error(-32602, "Invalid parameters")
    if method == "initialize":
        result = {"protocolVersion": VERSION, "capabilities": {"tools": {}},
                  "serverInfo": {"name": "shiftfree", "version": "2.0.0"}}
    elif method == "ping":
        result = {}
    elif method == "tools/list":
        result = {"tools": TOOLS}
    elif method == "tools/call":
        name = params.get("name")
        if name not in [item["name"] for item in TOOLS]:
            return error(-32602, "Unknown tool")
        output = invoke(path, name, params.get("arguments", {}))
        result = {"content": [{"type": "text", "text": json.dumps(output)}],
                  "isError": "error" in output}
    else:
        return error(-32601, "Method not found")
    return {**response, "result": result}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--session", type=Path, default=PAIRING)
    parser.add_argument("command", choices=["pair", "forget", "mcp"] + [t["name"] for t in TOOLS])
    parser.add_argument("arguments", nargs="?", type=json.loads, default={})
    options = parser.parse_args()
    if options.command == "pair":
        try:
            pair(options.session)
        except (ValueError, OSError):
            parser.error("Use an interactive terminal and the complete Wi-Fi address and session key.")
    elif options.command == "forget":
        options.session.unlink(missing_ok=True)
    elif options.command == "mcp":
        for line in sys.stdin.buffer:
            response = respond(options.session, line)
            if response is not None:
                print(json.dumps(response), flush=True)
    else:
        output = invoke(options.session, options.command, options.arguments)
        print(json.dumps(output))
        return int("error" in output)
    return 0


if __name__ == "__main__":
    sys.exit(main())
