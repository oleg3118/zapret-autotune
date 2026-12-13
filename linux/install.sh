#!/usr/bin/env bash
# Install the zapret autotune autopilot on Linux (systemd timer).
#   ./install.sh
# Overridable env:
#   ZAPRET_DIR   bundle dir with conf.env + zapret-latest/ + nfqws   (default ~/zapret-discord-youtube-linux)
#   INSTALL_DIR  where the autopilot lives                            (default ~/dpi-autopilot)
#   SERVICE      zapret systemd unit                                  (default zapret_discord_youtube.service)
set -e
SELF=$(dirname "$(realpath "$0")")
INSTALL_DIR=${INSTALL_DIR:-$HOME/dpi-autopilot}
ZAPRET_DIR=${ZAPRET_DIR:-$HOME/zapret-discord-youtube-linux}
SERVICE=${SERVICE:-zapret_discord_youtube.service}

echo "autopilot -> $INSTALL_DIR"
echo "zapret    -> $ZAPRET_DIR"
[ -f "$ZAPRET_DIR/conf.env" ] || { echo "ERROR: $ZAPRET_DIR/conf.env not found. Set ZAPRET_DIR."; exit 1; }
command -v python3 >/dev/null || { echo "ERROR: python3 required"; exit 1; }
command -v curl    >/dev/null || { echo "ERROR: curl required"; exit 1; }

mkdir -p "$INSTALL_DIR/state"
cp "$SELF/canary.py" "$SELF/autopilot.sh" "$INSTALL_DIR/"
chmod +x "$INSTALL_DIR/autopilot.sh" "$INSTALL_DIR/canary.py"

# config
cat > "$INSTALL_DIR/config" <<EOF
ZAPRET_DIR=$ZAPRET_DIR
SVC=$SERVICE
THRESH=2
PROBE_TO=8
EOF

# seed DNS cache (builtin fallbacks live in canary.py anyway)
if [ -f "$SELF/dns_cache.example.json" ] && [ ! -f "$INSTALL_DIR/dns_cache.json" ]; then
  cp "$SELF/dns_cache.example.json" "$INSTALL_DIR/dns_cache.json"
fi

# optional CLI helper
if [ -f "$SELF/dtest" ]; then sudo install -m 755 "$SELF/dtest" /usr/local/bin/dtest || true; fi

# systemd units with the real install path
for u in dpi-autopilot.service dpi-autopilot.timer; do
  sed "s#__AP__#$INSTALL_DIR#g" "$SELF/systemd/$u" | sudo tee "/etc/systemd/system/$u" >/dev/null
done
sudo systemctl daemon-reload
sudo systemctl enable --now dpi-autopilot.timer

echo
echo "Done. Timer:"
systemctl list-timers dpi-autopilot.timer --no-pager | sed -n '2p'
echo "Log:   tail -f $INSTALL_DIR/autopilot.log"
echo "Force a re-tune now:  sudo $INSTALL_DIR/autopilot.sh tune"
