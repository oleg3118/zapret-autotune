#!/usr/bin/env bash
# autopilot.sh - self re-tuning DPI bypass for zapret (Linux).
# Detects degradation with canary.py and, when the current .bat strategy stops
# bypassing, sweeps the available strategies through the real service, applies the
# best working one and remembers it per network. Safe against provider outages.
#
# Usage: autopilot.sh {run|check|tune}   (run = one cycle; schedule via systemd timer)
set -u
SELF=$(realpath "$0"); AP=$(dirname "$SELF")
[ -f "$AP/config" ] && . "$AP/config"

ZAPRET_DIR=${ZAPRET_DIR:-/home/vertu/zapret-discord-youtube-linux}
SVC=${SVC:-zapret_discord_youtube.service}
THRESH=${THRESH:-2}          # consecutive unhealthy checks before tuning
PROBE_TO=${PROBE_TO:-8}
CONF=$ZAPRET_DIR/conf.env
STATE=$AP/state
CANARY=$AP/canary.py
mkdir -p "$STATE"
log(){ echo "[$(date '+%F %T')] $*" | tee -a "$AP/autopilot.log"; }

evalscore(){ python3 "$CANARY" --group youtube --group discord --group general \
    --timeout "$PROBE_TO" --json 2>/dev/null \
    | python3 -c 'import sys,json;d=json.load(sys.stdin)["score"];print(d["healthy"],d["ok"],d["need"],d["yt_ok"],d["avg_ms"])'; }

cur_strategy(){ grep -oP '^strategy=\K.*' "$CONF" 2>/dev/null; }

apply(){ # $1 = .bat name
  local f=$1 SUDO=""
  [ "$(id -u)" -ne 0 ] && SUDO="sudo"
  if grep -q '^strategy=' "$CONF" 2>/dev/null; then
    sed -i "s/^strategy=.*/strategy=$f/" "$CONF"
  else
    echo "strategy=$f" >> "$CONF"
  fi
  $SUDO systemctl restart "$SVC" >/dev/null 2>&1
  sleep 2
}

netkey(){
  local gw ifc mac
  gw=$(ip route get 1.1.1.1 2>/dev/null | grep -oP 'via \K[0-9.]+' | head -1)
  ifc=$(ip route get 1.1.1.1 2>/dev/null | grep -oP 'dev \K\S+' | head -1)
  mac=$(ip neigh show "${gw:-x}" 2>/dev/null | grep -oiP '([0-9a-f]{2}:){5}[0-9a-f]{2}' | head -1)
  echo "${ifc:-?}__${gw:-?}__${mac:-?}"
}

# Is the physical internet up at all (provider/route)? Independent of DPI. Avoids
# tuning (pointless + thrashy) during a provider outage.
base_online(){
  ip route get 1.1.1.1 >/dev/null 2>&1 || return 1
  local hp h p
  for hp in 1.1.1.1:443 8.8.8.8:53 77.88.8.8:443; do
    h=${hp%:*}; p=${hp#*:}
    if timeout 4 bash -c "exec 3<>/dev/tcp/$h/$p" 2>/dev/null; then return 0; fi
  done
  return 1
}

tune(){
  local cur best besth bestok f h ok need hk avg
  cur=$(cur_strategy)
  if ! base_online; then log "TUNE skip: base internet OFFLINE (provider) - skip"; return 0; fi
  log "== TUNE start (current=$cur) =="
  read -r h ok need hk avg <<<"$(evalscore)"
  log "baseline: healthy=$h ok=$ok yt=$hk avg=${avg}ms"
  best=$cur; besth=$h; bestok=$ok
  if [ "$h" = "True" ]; then log "already healthy - no tune"; return 0; fi
  local cands=()
  for f in general_fake_tls_auto.bat general_fake_tls_auto_alt.bat general_fake_tls_auto_alt2.bat \
           general_fake_tls_auto_alt3.bat general_alt.bat general_alt2.bat general_alt3.bat \
           general_alt4.bat general_alt5.bat general_alt6.bat general_alt7.bat general_alt8.bat \
           general_alt9.bat general_alt11.bat general_alt12.bat general_simple_fake.bat \
           general_simple_fake_alt.bat general_simple_fake_alt2.bat general.bat; do
    [ -f "$ZAPRET_DIR/zapret-latest/$f" ] && cands+=("$f")
  done
  for f in "$ZAPRET_DIR"/custom-strategies/*.bat; do [ -f "$f" ] && cands+=("$(basename "$f")"); done
  for f in "${cands[@]}"; do
    [ "$f" = "$cur" ] && continue
    if ! base_online; then log "base dropped mid-tune -> abort, restore $cur"; best=$cur; besth=False; break; fi
    log "try $f"; apply "$f"
    read -r h ok need hk avg <<<"$(evalscore)"
    log "  -> healthy=$h ok=$ok yt=$hk avg=${avg}ms"
    if [ "$h" = "True" ]; then log "FOUND working: $f (ok=$ok)"; best=$f; besth=True; bestok=$ok; break; fi
    if [ "${ok:-0}" -gt "${bestok:-0}" ]; then best=$f; bestok=$ok; fi
  done
  apply "$best"
  log "== TUNE done: applied=$best healthy=$besth ok=$bestok =="
  echo "$(netkey) $best $(date +%s)" >> "$STATE/memory.txt"
  : > "$STATE/miss"
}

case "${1:-run}" in
  check)
    read -r h ok need hk avg <<<"$(evalscore)"
    log "check: healthy=$h ok=$ok/$need yt=$hk avg=${avg}ms"
    [ "$h" = "True" ] ;;
  tune) tune ;;
  run)
    if ! base_online; then log "run: base internet OFFLINE (provider) - skip, waiting"; : > "$STATE/miss"; exit 0; fi
    read -r h ok need hk avg <<<"$(evalscore)"
    log "run: healthy=$h ok=$ok/$need yt=$hk avg=${avg}ms"
    if [ "$h" = "True" ]; then : > "$STATE/miss"; exit 0; fi
    m=$(( $(cat "$STATE/miss" 2>/dev/null || echo 0) + 1 )); echo "$m" > "$STATE/miss"
    log "unhealthy, miss=$m/$THRESH"
    [ "$m" -ge "$THRESH" ] && tune ;;
  *) echo "usage: $0 {check|tune|run}"; exit 2 ;;
esac
