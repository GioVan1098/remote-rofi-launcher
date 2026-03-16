#!/usr/bin/env python3
"""
rofi-bridge — LAN HTTP daemon for Remote Rofi Launcher.

Endpoints (all require Bearer token):
  GET  /config  → returns ~/.config/rofi-menu/config.json
  POST /run     → body: {"path": ["Menu", "Item"]} → executes matched command
"""

import json
import os
import socket
import subprocess
import sys
import tomllib
from http.server import HTTPServer, BaseHTTPRequestHandler
from zeroconf import ServiceInfo, Zeroconf

CONFIG_TOML  = os.path.expanduser("~/.config/rofi-bridge/config.toml")
ROFI_CONFIG  = os.path.expanduser("~/.config/rofi-menu/config.json")
SERVICE_TYPE = "_rofi-bridge._tcp.local."


def load_config():
    try:
        with open(CONFIG_TOML, "rb") as f:
            return tomllib.load(f)
    except FileNotFoundError:
        sys.exit(f"[!] Config not found: {CONFIG_TOML}\n    Run setup.sh first.")
    except tomllib.TOMLDecodeError as e:
        sys.exit(f"[!] Invalid TOML: {e}")


def get_lan_ip():
    """Returns the LAN IP (no data is actually sent to 8.8.8.8)."""
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.connect(("8.8.8.8", 80))
        return s.getsockname()[0]


def find_command(tree, path):
    """
    Traverses the config JSON tree following path (list of label strings).
    Input:  tree — parsed config.json dict; path — list of label keys.
    Output: (cmd, cwd, env) on success; None if path is invalid or not a command.
    """
    node = tree
    for key in path:
        if not isinstance(node, dict) or key not in node:
            return None
        node = node[key]

    if isinstance(node, str):
        return node, None, {}

    if isinstance(node, dict) and "::cmd" in node:
        cmd = node["::cmd"]
        cwd = node.get("::cwd")
        env = node.get("::env", {})
        if cwd:
            cwd = os.path.expanduser(cwd)
        return cmd, cwd, env

    return None


cfg   = load_config()
TOKEN = cfg.get("token", "")
PORT  = cfg.get("port", 7070)

if not TOKEN or TOKEN == "CHANGE_ME_run_setup.sh_to_generate":
    sys.exit("[!] Set a real token in config.toml before running.")


class Handler(BaseHTTPRequestHandler):
    def log_message(self, fmt, *args):
        print(f"  [{self.address_string()}] {fmt % args}")

    def auth_ok(self):
        return self.headers.get("Authorization", "") == f"Bearer {TOKEN}"

    def reply(self, code, body="ok", ct="text/plain"):
        data = body.encode() if isinstance(body, str) else body
        self.send_response(code)
        self.send_header("Content-Type", ct)
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def do_GET(self):
        if not self.auth_ok():
            print(f"  [!] 401 from {self.address_string()}")
            return self.reply(401, "Unauthorized")

        if self.path == "/config":
            try:
                self.reply(200, open(ROFI_CONFIG).read(), "application/json")
            except OSError as e:
                self.reply(500, str(e))
        else:
            self.reply(404, "Not Found")

    def do_POST(self):
        if not self.auth_ok():
            print(f"  [!] 401 from {self.address_string()}")
            return self.reply(401, "Unauthorized")

        if self.path == "/run":
            length = int(self.headers.get("Content-Length", 0))
            try:
                body = json.loads(self.rfile.read(length))
                path = body.get("path", [])

                if not isinstance(path, list) or not path:
                    return self.reply(400, "invalid path")

                with open(ROFI_CONFIG) as f:
                    tree = json.load(f)

                result = find_command(tree, path)
                if result is None:
                    print(f"  [-] Unknown path: {path}")
                    return self.reply(400, "unknown action")

                cmd, cwd, extra_env = result
                env = {**os.environ, "DISPLAY": ":0", **extra_env}

                subprocess.Popen(
                    ["sh", "-c", cmd],
                    env=env,
                    cwd=cwd,
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                )
                print(f"  [+] {' > '.join(path)}  →  {cmd}")
                self.reply(200, "ok")

            except (json.JSONDecodeError, OSError) as e:
                self.reply(400, str(e))
        else:
            self.reply(404, "Not Found")


def main():
    lan_ip = get_lan_ip()
    print(f"[*] rofi-bridge starting")
    print(f"    LAN IP : {lan_ip}")
    print(f"    Port   : {PORT}")

    info = ServiceInfo(
        SERVICE_TYPE,
        f"rofi-bridge.{SERVICE_TYPE}",
        addresses=[socket.inet_aton(lan_ip)],
        port=PORT,
        properties={"v": "1"},
    )
    zc = Zeroconf(interfaces=[lan_ip])
    zc.register_service(info)
    print(f"    mDNS   : rofi-bridge._rofi-bridge._tcp.local registered")

    server = HTTPServer((lan_ip, PORT), Handler)
    print(f"[*] Ready.\n")

    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("\n[*] Stopping...")
    finally:
        zc.unregister_service(info)
        zc.close()


if __name__ == "__main__":
    main()
