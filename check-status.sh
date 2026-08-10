#!/usr/bin/env bash
# Друкує "online" або "offline" залежно від доступності камери на RTSP_PORT.
# Використовується KDE-плазмоїдом статусу камери.
set -u

source /usr/bin/camera-viewer
[ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"

ip=""
[ -f "$CONFIG_FILE" ] && ip="$(cat "$CONFIG_FILE")"
[ -z "$ip" ] && ip="$DEFAULT_IP"

if check_port "$ip"; then
    echo "online"
    exit 0
fi

new_ip="$(autodiscover_camera)"
if [ -n "$new_ip" ] && check_port "$new_ip"; then
    echo "$new_ip" > "$CONFIG_FILE"
    echo "online"
else
    echo "offline"
fi
