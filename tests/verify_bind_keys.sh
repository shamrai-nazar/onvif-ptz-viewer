#!/usr/bin/env bash
# Смоук-тест для config/bind_keys.lua: симулює натискання клавіш через mpv IPC,
# без фізичної участі й без реальної камери. Перевіряє механізм передачі
# config_dir/lang через --script-opts і що OSD-повідомлення (prompt, conflict,
# saved) виводяться потрібною мовою (bind_keys.lua дублює їх у mpv-лог через
# mp.msg.info, бо mpv не дає прочитати поточний OSD-текст через IPC/лог іншим шляхом).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0

run_check() {
    local lang="$1" expected_saved="$2" expected_press_key="$3" expected_key_used="$4"
    local tmpdir sock config_dir
    tmpdir="$(mktemp -d)"
    sock="$tmpdir/bind_keys_verify.sock"
    config_dir="$tmpdir/config"
    mkdir -p "$config_dir"

    mpv --idle --vo=null --no-config --input-ipc-server="$sock" \
        --script-opts="bindkeys-config_dir=$config_dir,bindkeys-lang=$lang" \
        --script="$PROJECT_DIR/config/bind_keys.lua" \
        --msg-level=all=info > "$tmpdir/mpv.log" 2>&1 &
    local mpv_pid=$!
    sleep 1

    send() {
        python3 -c "
import socket, sys
s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
s.connect('$sock')
s.sendall(('{\"command\": [\"keypress\", \"' + sys.argv[1] + '\"]}\n').encode())
s.close()
" "$1"
    }

    send "a"; sleep 0.3
    send "a"; sleep 0.3
    send "b"; sleep 0.3
    send "c"; sleep 0.3
    send "d"; sleep 0.5

    kill "$mpv_pid" 2>/dev/null
    wait "$mpv_pid" 2>/dev/null

    if grep -qi "lua error\|traceback" "$tmpdir/mpv.log"; then
        echo "FAIL ($lang): Lua-помилка в лозі mpv:"
        cat "$tmpdir/mpv.log"
        rm -rf "$tmpdir"
        FAILURES=$((FAILURES + 1))
        return
    fi

    local expected_bindings='a=left
b=right
c=up
d=down'
    local actual_bindings
    actual_bindings="$(cat "$config_dir/keybindings.conf" 2>/dev/null)"

    if [ "$actual_bindings" != "$expected_bindings" ]; then
        echo "FAIL ($lang): keybindings.conf не збігається з очікуваним"
        echo "очікував:"; echo "$expected_bindings"
        echo "отримав:"; echo "$actual_bindings"
        rm -rf "$tmpdir"
        FAILURES=$((FAILURES + 1))
        return
    fi

    if ! grep -qF "$expected_saved" "$tmpdir/mpv.log"; then
        echo "FAIL ($lang): у лозі mpv немає повідомлення '$expected_saved'"
        rm -rf "$tmpdir"
        FAILURES=$((FAILURES + 1))
        return
    fi

    if ! grep -qF "$expected_press_key" "$tmpdir/mpv.log"; then
        echo "FAIL ($lang): у лозі mpv немає повідомлення '$expected_press_key'"
        rm -rf "$tmpdir"
        FAILURES=$((FAILURES + 1))
        return
    fi

    if ! grep -qF "$expected_key_used" "$tmpdir/mpv.log"; then
        echo "FAIL ($lang): у лозі mpv немає повідомлення '$expected_key_used'"
        rm -rf "$tmpdir"
        FAILURES=$((FAILURES + 1))
        return
    fi

    echo "PASS ($lang): bind_keys.lua коректно записав keybindings.conf і вивів локалізовані повідомлення"
    rm -rf "$tmpdir"
}

run_check "uk" "Прив'язки збережено у" "Натисни клавішу для LEFT" "Клавіша 'a' вже зайнята під LEFT. Натисни іншу."
run_check "en" "Bindings saved to" "Press a key for LEFT" "Key 'a' is already used for LEFT. Press another one."

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES перевірок провалено"
    exit 1
fi
echo "Усі перевірки bind_keys.lua пройдено"
