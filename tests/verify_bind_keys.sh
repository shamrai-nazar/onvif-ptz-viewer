#!/usr/bin/env bash
# Смоук-тест для config/bind_keys.lua: симулює натискання клавіш через mpv IPC,
# без фізичної участі й без реальної камери. Перевіряє саме той механізм
# передачі config_dir через --script-opts, зміна якого раніше (в іншій фічі)
# спричинила критичний краш, непомічений на етапі рев'ю окремих файлів.
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
TMPDIR="$(mktemp -d)"
SOCK="$TMPDIR/bind_keys_verify.sock"
CONFIG_DIR="$TMPDIR/config"
mkdir -p "$CONFIG_DIR"

mpv --idle --vo=null --no-config --input-ipc-server="$SOCK" \
    --script-opts="bindkeys-config_dir=$CONFIG_DIR" \
    --script="$PROJECT_DIR/config/bind_keys.lua" \
    --msg-level=all=info > "$TMPDIR/mpv.log" 2>&1 &
MPV_PID=$!
sleep 1

send() {
    python3 -c "
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect('$SOCK')
s.sendall(('{\"command\": [\"keypress\", \"' + sys.argv[1] + '\"]}\n').encode())
s.close()
" "$1"
}

send "a"; sleep 0.3
send "b"; sleep 0.3
send "c"; sleep 0.3
send "d"; sleep 0.5

kill "$MPV_PID" 2>/dev/null
wait "$MPV_PID" 2>/dev/null

if grep -qi "lua error\|traceback" "$TMPDIR/mpv.log"; then
    echo "FAIL: Lua-помилка в лозі mpv:"
    cat "$TMPDIR/mpv.log"
    rm -rf "$TMPDIR"
    exit 1
fi

expected='a=left
b=right
c=up
d=down'
actual="$(cat "$CONFIG_DIR/keybindings.conf" 2>/dev/null)"

if [ "$actual" = "$expected" ]; then
    echo "PASS: bind_keys.lua коректно записав keybindings.conf через --script-opts config_dir"
else
    echo "FAIL: очікував:"
    echo "$expected"
    echo "отримав:"
    echo "$actual"
    rm -rf "$TMPDIR"
    exit 1
fi

rm -rf "$TMPDIR"
echo "Усі перевірки bind_keys.lua пройдено"
