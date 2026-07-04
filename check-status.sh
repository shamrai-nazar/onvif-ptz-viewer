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
else
    echo "offline"
fi
