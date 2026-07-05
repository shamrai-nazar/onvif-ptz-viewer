#!/usr/bin/env bash
# Інтерактивна прив'язка PTZ-клавіш: натисни кнопку, яку хочеш призначити.
set -u

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"
LUA_SCRIPT="/usr/lib/onvif-ptz-viewer/bind_keys.lua"
SETTINGS_FILE="$CONFIG_DIR/config"
LANG_UI="uk"

declare -A MSG_UK=(
    [mpv_missing]="Помилка: mpv не встановлено."
    [lua_missing]="Помилка: не знайдено"
    [mpv_title]="Прив'язка клавіш PTZ"
)
declare -A MSG_EN=(
    [mpv_missing]="Error: mpv is not installed."
    [lua_missing]="Error: could not find"
    [mpv_title]="PTZ Key Binding"
)
declare -g -n MSG=MSG_UK

resolve_messages() {
    case "${LANG_UI:-uk}" in
        en) declare -g -n MSG=MSG_EN ;;
        *)  declare -g -n MSG=MSG_UK ;;
    esac
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    [ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"
    resolve_messages

    if ! command -v mpv >/dev/null 2>&1; then
        echo "${MSG[mpv_missing]}" >&2
        exit 1
    fi

    if [ ! -f "$LUA_SCRIPT" ]; then
        echo "${MSG[lua_missing]} $LUA_SCRIPT" >&2
        exit 1
    fi

    mkdir -p "$CONFIG_DIR"

    exec mpv --idle --force-window --title="${MSG[mpv_title]}" \
        --script-opts="bindkeys-config_dir=$CONFIG_DIR,bindkeys-lang=$LANG_UI" \
        --script="$LUA_SCRIPT"
fi
