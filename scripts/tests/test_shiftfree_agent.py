import base64
import importlib.util
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from scripts import shiftfree_agent as agent


class AgentTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "session"
        self.key = os.urandom(32)
        self.code = "192.168.1.5 " + base64.b64encode(self.key).decode()
        with patch.object(sys.stdin, "isatty", return_value=True), patch("getpass.getpass", return_value=self.code):
            agent.pair(self.path)

    def test_pairing_scope(self):
        self.assertEqual(self.path.stat().st_mode & 0o777, 0o600)
        self.assertEqual(agent.parse_pairing(self.path.read_text()), ("192.168.1.5", self.key))
        for code in ["192.168.1.1 YQ==", self.code.replace("192.168.1.5", "8.8.8.8"), "file.json"]:
            with self.assertRaises(ValueError):
                agent.parse_pairing(code)

    def test_no_approval_or_destination_arguments(self):
        for name, args in [("clock_out", {"approved": True}), ("jobs", {"host": "other"}),
                           ("edit_shift", {}), ("delete_shift", {})]:
            self.assertIn("error", agent.invoke(self.path, name, args))

    def test_stdio(self):
        requests = [
            {"id": 1, "method": "initialize", "params": {"protocolVersion": agent.VERSION}},
            {"method": "notifications/initialized"},
            {"id": 2, "method": "tools/list"},
            {"id": 3, "method": "tools/call", "params": {"name": "clock_out", "arguments": {"approve": True}}},
            {"id": 4, "method": "tools/call", "params": {"name": "delete"}},
        ]
        lines = "".join(json.dumps(dict(row, jsonrpc="2.0")) + "\n" for row in requests)
        cmd = [sys.executable, agent.__file__, "--session", str(self.path), "mcp"]
        output = subprocess.check_output(cmd, input=lines, text=True)
        self.assertNotIn(self.code, output)
        init, listing, call, bad = map(json.loads, output.splitlines())
        self.assertEqual(init["result"]["protocolVersion"], agent.VERSION)
        tools = listing["result"]["tools"]
        self.assertEqual(len(tools), 8)
        self.assertEqual({t["name"] for t in tools if not t["annotations"]["readOnlyHint"]},
                         {"add_shift", "edit_shift", "clock_in", "clock_out"})
        self.assertTrue(call["result"]["isError"])
        self.assertEqual(bad["error"]["code"], -32602)

    @unittest.skipUnless(importlib.util.find_spec("cryptography"), "Install client dependencies")
    def test_encrypted_exchange(self):
        from cryptography.hazmat.primitives.ciphers.aead import AESGCM
        cipher = AESGCM(self.key)
        challenge = os.urandom(16)
        with patch("socket.create_connection") as connect:
            sock = connect.return_value.__enter__.return_value

            def answer(packet):
                self.assertEqual(int.from_bytes(packet[:4], "big"), len(packet) - 4)
                nonce = packet[4:16]
                plain = cipher.decrypt(nonce, packet[16:], challenge + bytes([0]))
                self.assertEqual(json.loads(plain), {"name": "clock_out", "arguments": {}})
                reply = os.urandom(12)
                body = cipher.encrypt(reply, b'{"error":"Declined"}', challenge + nonce + bytes([1]))
                sock.recv.side_effect = [reply + body, b""]

            sock.recv.side_effect = [challenge[:8], challenge[8:]]
            sock.sendall.side_effect = answer
            self.assertEqual(agent.invoke(self.path, "clock_out", {}), {"error": "Declined"})
            sock.sendall.side_effect = None
            sock.recv.side_effect = [challenge, os.urandom(64), b""]
            self.assertIn("No verified response", agent.invoke(self.path, "jobs", {})["error"])
