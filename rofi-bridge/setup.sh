#!/usr/bin/env bash
set -e

BRIDGE_DIR="$HOME/.config/rofi-bridge"
VENV_DIR="$BRIDGE_DIR/venv"
SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"

echo "[1/5] Creating config directory..."
mkdir -p "$BRIDGE_DIR"

echo "[2/5] Creating Python virtual environment..."
python3 -m venv "$VENV_DIR"
"$VENV_DIR/bin/pip" install --quiet zeroconf

echo "[3/5] Installing bridge script..."
cp "$SCRIPT_DIR/bridge.py" "$BRIDGE_DIR/bridge.py"
chmod +x "$BRIDGE_DIR/bridge.py"

echo "[4/5] Generating token..."
TOKEN=$(openssl rand -base64 32)

if [ -f "$BRIDGE_DIR/config.toml" ]; then
    echo "    config.toml already exists — NOT overwriting."
    echo "    Your existing token is preserved."
else
    cat > "$BRIDGE_DIR/config.toml" << EOF
token = "$TOKEN"
port  = 7070
EOF
    echo "    config.toml created."
fi

echo "[5/5] Installing systemd user service..."
mkdir -p "$HOME/.config/systemd/user"
cat > "$HOME/.config/systemd/user/rofi-bridge.service" << EOF
[Unit]
Description=rofi-bridge LAN daemon
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
ExecStart=$VENV_DIR/bin/python3 $BRIDGE_DIR/bridge.py
Restart=on-failure
RestartSec=5
Environment=HOME=$HOME

[Install]
WantedBy=default.target
EOF

systemctl --user daemon-reload
systemctl --user enable --now rofi-bridge

echo ""
echo "============================================"
echo " SETUP COMPLETE"
echo "============================================"
echo ""
echo " Token (inseriscilo nell'app Android):"
echo ""
cat "$BRIDGE_DIR/config.toml" | grep token | awk -F'"' '{print "  " $2}'
echo ""
echo " Stato servizio:"
systemctl --user status rofi-bridge --no-pager -l
echo ""
echo " Comandi utili:"
echo "   systemctl --user status rofi-bridge"
echo "   systemctl --user restart rofi-bridge"
echo "   journalctl --user -u rofi-bridge -f"
echo "============================================"
