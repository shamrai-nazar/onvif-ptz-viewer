#!/usr/bin/env bash
# Інтерактивна прив'язка PTZ-клавіш: натисни кнопку, яку хочеш призначити.
set -u

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"
LUA_SCRIPT="/usr/lib/onvif-ptz-viewer/bind_keys.lua"

if ! command -v mpv >/dev/null 2>&1; then
    echo "Помилка: mpv не встановлено." >&2
    exit 1
fi

if [ ! -f "$LUA_SCRIPT" ]; then
    echo "Помилка: не знайдено $LUA_SCRIPT" >&2
    exit 1
fi

mkdir -p "$CONFIG_DIR"

exec mpv --idle --force-window --title="Прив'язка клавіш PTZ" \
    --script-opts="bindkeys-config_dir=$CONFIG_DIR" \
    --script="$LUA_SCRIPT"
