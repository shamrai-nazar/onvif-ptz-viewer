#!/usr/bin/env bash
# Викликається з mpv input.conf: ptz_move.sh <left|right|up|down>
set -u

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"
PTZ_MOVE_PY="/usr/lib/onvif-ptz-viewer/ptz_move.py"

CONFIG_FILE="$CONFIG_DIR/ip.conf"
SETTINGS_FILE="$CONFIG_DIR/config"
ONVIF_PORT=8899
PROFILE_TOKEN="PROFILE_000"
STEP=0.15
VELOCITY=0.7

mkdir -p "$CONFIG_DIR"
[ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"

ip="$(cat "$CONFIG_FILE" 2>/dev/null)"
[ -z "$ip" ] && exit 0

python3 "$PTZ_MOVE_PY" "$ip" "$ONVIF_PORT" "$PROFILE_TOKEN" "$1" "$STEP" "$VELOCITY" 2>/dev/null
