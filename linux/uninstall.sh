#!/usr/bin/env bash
# Uninstall the zapret autotune autopilot on Linux: disable + stop the timer and remove units.
#   ./uninstall.sh            # remove systemd units, keep scripts/data
#   ./uninstall.sh --purge    # also delete the install dir and /usr/local/bin/dtest
# Stop/start without uninstalling:
#   sudo systemctl stop  dpi-autopilot.timer
#   sudo systemctl start dpi-autopilot.timer
set -e
INSTALL_DIR=${INSTALL_DIR:-$HOME/dpi-autopilot}
SVC=dpi-autopilot.service
TIM=dpi-autopilot.timer

sudo systemctl disable --now "$TIM" 2>/dev/null || true
sudo systemctl stop "$SVC" 2>/dev/null || true
sudo rm -f "/etc/systemd/system/$SVC" "/etc/systemd/system/$TIM"
sudo systemctl daemon-reload
echo "[ok] timer disabled, systemd units removed"

if [ "${1:-}" = "--purge" ]; then
  sudo rm -f /usr/local/bin/dtest
  rm -rf "$INSTALL_DIR"
  echo "[ok] purged $INSTALL_DIR and /usr/local/bin/dtest"
else
  echo "[i] scripts/data kept in $INSTALL_DIR (re-run with --purge to delete)"
fi
