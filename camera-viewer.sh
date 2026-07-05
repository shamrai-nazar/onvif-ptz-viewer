#!/usr/bin/env bash
# Перегляд RTSP-камери: підключення за збереженою IP, автопошук при невдачі.
set -u

CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"
PTZ_SCRIPT="/usr/lib/onvif-ptz-viewer/ptz_move.sh"
WS_DISCOVER_SCRIPT="/usr/lib/onvif-ptz-viewer/ws_discover_camera.py"

RTSP_PORT=554
DEFAULT_IP="192.168.10.3"
CONFIG_FILE="$CONFIG_DIR/ip.conf"
KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
SETTINGS_FILE="$CONFIG_DIR/config"
MAX_SCAN_ATTEMPTS=3
SCAN_TIMEOUT=0.3
CONNECT_TIMEOUT=2
WS_DISCOVER_TIMEOUT=1.5
LANG_UI="uk"

declare -A MSG_UK=(
    [notify_title]="Камера"
    [mpv_title]="Камера"
    [scan_failed]="Не вдалося знайти камеру в мережі після $MAX_SCAN_ATTEMPTS спроб автопошуку."
)
declare -A MSG_EN=(
    [notify_title]="Camera"
    [mpv_title]="Camera"
    [scan_failed]="Could not find the camera on the network after $MAX_SCAN_ATTEMPTS discovery attempts."
)
declare -g -n MSG=MSG_UK

resolve_messages() {
    case "${LANG_UI:-uk}" in
        en) declare -g -n MSG=MSG_EN ;;
        *)  declare -g -n MSG=MSG_UK ;;
    esac
}

generate_mpv_input_conf() {
    local -A key_for=( [left]="MBTN_BACK" [right]="MBTN_FORWARD" [up]="WHEEL_UP" [down]="WHEEL_DOWN" )

    if [ -f "$KEYBINDINGS_FILE" ]; then
        local key dir
        while IFS='=' read -r key dir || [ -n "${key:-}" ]; do
            case "$dir" in
                left|right|up|down) key_for["$dir"]="$key" ;;
            esac
        done < "$KEYBINDINGS_FILE"
    fi

    {
        printf '%s run "%s" "left"\n' "${key_for[left]}" "$PTZ_SCRIPT"
        printf '%s run "%s" "right"\n' "${key_for[right]}" "$PTZ_SCRIPT"
        printf '%s run "%s" "up"\n' "${key_for[up]}" "$PTZ_SCRIPT"
        printf '%s run "%s" "down"\n' "${key_for[down]}" "$PTZ_SCRIPT"
    } > "$CONFIG_DIR/mpv-input.conf"
}

notify_error() {
    local msg="$1"
    notify-send -u critical "${MSG[notify_title]}" "$msg" 2>/dev/null
    echo "$msg" >&2
}

check_port() {
    local ip="$1"
    timeout "$CONNECT_TIMEOUT" bash -c "echo >/dev/tcp/$ip/$RTSP_PORT" 2>/dev/null
}

current_subnet() {
    ip -4 addr show scope global up 2>/dev/null \
        | awk '/inet /{print $2}' | head -n1 | cut -d. -f1-3
}

scan_for_camera() {
    local subnet tmp
    subnet="$(current_subnet)"
    [ -z "$subnet" ] && return 1

    tmp="$(mktemp)"
    for i in $(seq 1 254); do
        (timeout "$SCAN_TIMEOUT" bash -c "echo >/dev/tcp/$subnet.$i/$RTSP_PORT" 2>/dev/null \
            && echo "$subnet.$i" >>"$tmp") &
    done
    wait

    local result=""
    if [ -s "$tmp" ]; then
        result="$(head -n1 "$tmp")"
    fi
    rm -f "$tmp"

    [ -n "$result" ] && { echo "$result"; return 0; }
    return 1
}

ws_discover_camera() {
    local subnet result
    subnet="$(current_subnet)"
    [ -z "$subnet" ] && return 1
    [ -x "$WS_DISCOVER_SCRIPT" ] || return 1

    result="$(python3 "$WS_DISCOVER_SCRIPT" "$subnet" "$WS_DISCOVER_TIMEOUT" 2>/dev/null | head -n1)"
    [ -n "$result" ] && { echo "$result"; return 0; }
    return 1
}

autodiscover_camera() {
    local ip
    ip="$(ws_discover_camera)"
    if [ -n "$ip" ]; then
        echo "$ip"
        return 0
    fi
    ip="$(scan_for_camera)"
    [ -n "$ip" ] && { echo "$ip"; return 0; }
    return 1
}

if [[ "${BASH_SOURCE[0]}" == "${0}" ]]; then
    mkdir -p "$CONFIG_DIR"
    [ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"
    resolve_messages
    saved_ip=""
    [ -f "$CONFIG_FILE" ] && saved_ip="$(cat "$CONFIG_FILE")"
    [ -z "$saved_ip" ] && saved_ip="$DEFAULT_IP"

    ip_to_use=""

    if check_port "$saved_ip"; then
        ip_to_use="$saved_ip"
    else
        attempt=1
        while [ "$attempt" -le "$MAX_SCAN_ATTEMPTS" ]; do
            new_ip="$(autodiscover_camera)"
            if [ -n "$new_ip" ] && check_port "$new_ip"; then
                ip_to_use="$new_ip"
                break
            fi
            attempt=$((attempt + 1))
        done
    fi

    if [ -z "$ip_to_use" ]; then
        notify_error "${MSG[scan_failed]}"
        exit 1
    fi

    echo "$ip_to_use" > "$CONFIG_FILE"

    generate_mpv_input_conf

    exec mpv --rtsp-transport=tcp --profile=low-latency \
        --no-fullscreen --autofit=90%x90% \
        --input-conf="$CONFIG_DIR/mpv-input.conf" \
        --title="${MSG[mpv_title]}" "rtsp://$ip_to_use:$RTSP_PORT/"
fi
