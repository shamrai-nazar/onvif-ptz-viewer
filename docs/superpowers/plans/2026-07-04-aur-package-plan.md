# AUR Package for camera-viewer Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn the project from a "portable folder" into a proper Arch package (`onvif-ptz-viewer-git`), ready to be built via `makepkg` and installed via `pacman`, with an entry appearing in the application menu.

**Architecture:** All paths that are currently computed relative to `SCRIPT_DIR` are replaced with fixed FHS paths (`/usr/bin`, `/usr/lib/onvif-ptz-viewer/`) plus an XDG user config (`~/.config/onvif-ptz-viewer/`). Hardcoded camera parameters are moved out into a user settings file. A `PKGBUILD`, a `.desktop` file, and a `LICENSE` are added; `install.sh`/`Install.desktop` are removed; a local git repository is initialized.

**Tech Stack:** bash, Python 3, Lua (mpv scripting), makepkg/pacman.

**Spec:** `docs/superpowers/specs/2026-07-04-aur-package-design.md`

**Note on scope:** publishing to a public git host and submitting to the AUR are out of scope for this plan (deliberately deferred by the user for later).

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `camera-viewer.sh` | Modify | XDG `CONFIG_DIR` instead of `SCRIPT_DIR`, hardcoded paths to internal files, reading the settings file |
| `ptz_move.sh` | Modify | Same as above + passing `VELOCITY` to `ptz_move.py` |
| `ptz_move.py` | Modify | `VELOCITY` becomes an optional CLI argument instead of a constant |
| `bind_keys.sh` | Modify | Hardcoded path to the Lua script, passing `CONFIG_DIR` via `--script-opts` |
| `config/bind_keys.lua` | Modify | Reading `config_dir` via `mp.get_opt()` instead of determining its own directory |
| `PKGBUILD` | Create | Build description for the `onvif-ptz-viewer-git` package |
| `onvif-ptz-viewer.desktop` | Create | Entry for the application menu |
| `LICENSE` | Create | MIT license text |
| `install.sh`, `Install.desktop` | Delete | Fully replaced by the package |
| `README.md` | Modify | Installation instructions via `makepkg`, new config path |
| `tests/test_generate_mpv_input_conf.sh` | Modify | Adapt to `CONFIG_DIR`/`PTZ_SCRIPT` instead of `SCRIPT_DIR` |
| `tests/fake_onvif_server.py`, `tests/test_ptz_move.sh` | Create | Automated test for passing `VELOCITY` into the HTTP body of the ONVIF request |
| `tests/verify_bind_keys.sh` | Create | Smoke test for `bind_keys.lua` via mpv IPC (the same technique that caught a critical bug in a previous feature) |

---

### Task 1: `camera-viewer.sh` — XDG CONFIG_DIR instead of SCRIPT_DIR

**Files:**
- Modify: `camera-viewer.sh` (entire file)
- Test: `tests/test_generate_mpv_input_conf.sh` (entire file)

- [ ] **Step 1: Update the tests for the new variables (they should fail)**

Replace the full contents of `tests/test_generate_mpv_input_conf.sh` with:

```bash
#!/usr/bin/env bash
# Tests for camera-viewer.sh (no physical camera/mpv required).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0

assert_eq() {
    local expected="$1" actual="$2" msg="$3"
    if [ "$expected" != "$actual" ]; then
        echo "FAIL: $msg (очікував: '$expected', отримав: '$actual')"
        FAILURES=$((FAILURES + 1))
    else
        echo "PASS: $msg"
    fi
}

test_source_does_not_run_main_logic() {
    local output
    output="$(timeout 2 bash -c "source '$PROJECT_DIR/camera-viewer.sh'; declare -F generate_mpv_input_conf >/dev/null && echo FUNCTIONS_LOADED")"
    assert_eq "FUNCTIONS_LOADED" "$output" "source не запускає основну логіку, функції доступні"
}

test_source_does_not_run_main_logic

# Джерелимо напряму, щоб мати доступ до generate_mpv_input_conf() у поточній оболонці.
source "$PROJECT_DIR/camera-viewer.sh"

test_defaults_when_no_keybindings_file() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    rm -f "$KEYBINDINGS_FILE"

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='MBTN_BACK run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "дефолтні прив'язки, коли keybindings.conf відсутній"
    rm -rf "$tmpdir"
}

test_override_from_keybindings_file() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
a=left
b=right
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='a run "/fake/ptz_move.sh" "left"
b run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "часткове перевизначення з keybindings.conf, решта — дефолти"
    rm -rf "$tmpdir"
}

test_invalid_direction_falls_back_to_default() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
x=diagonal
c=up
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='MBTN_BACK run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
c run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "невалідний напрямок ігнорується, валідний рядок застосовується"
    rm -rf "$tmpdir"
}

test_no_trailing_newline_last_line_processed() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    printf 'a=left\nb=right' > "$KEYBINDINGS_FILE"

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='a run "/fake/ptz_move.sh" "left"
b run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "остання строка без переводу на новий рядок обробляється коректно"
    rm -rf "$tmpdir"
}

test_last_line_wins_on_duplicate_direction() {
    local tmpdir; tmpdir="$(mktemp -d)"
    CONFIG_DIR="$tmpdir"
    PTZ_SCRIPT="/fake/ptz_move.sh"
    KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
a=left
b=left
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$CONFIG_DIR/mpv-input.conf")"
    expected='b run "/fake/ptz_move.sh" "left"
MBTN_FORWARD run "/fake/ptz_move.sh" "right"
WHEEL_UP run "/fake/ptz_move.sh" "up"
WHEEL_DOWN run "/fake/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "при дублюванні напрямку перемагає остання строка"
    rm -rf "$tmpdir"
}

test_defaults_when_no_keybindings_file
test_override_from_keybindings_file
test_invalid_direction_falls_back_to_default
test_no_trailing_newline_last_line_processed
test_last_line_wins_on_duplicate_direction

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

The key difference from the previous version: the tests no longer do
`mkdir -p "$tmpdir/config"` and no longer use a nested `config/` folder —
`CONFIG_DIR` is now itself the final folder (just as it will be in the real
`~/.config/onvif-ptz-viewer/`), with no intermediate `config/` subfolder.

- [ ] **Step 2: Run the tests, confirm they fail**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: FAIL for all tests except `test_source_does_not_run_main_logic` —
the current `camera-viewer.sh` doesn't yet know about the `CONFIG_DIR`/`PTZ_SCRIPT` variables

- [ ] **Step 3: Rewrite camera-viewer.sh**

Replace the full contents of `camera-viewer.sh` with:

```bash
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

mkdir -p "$CONFIG_DIR"
[ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"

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
    notify-send -u critical "Камера" "$msg" 2>/dev/null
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
                if [ "$new_ip" != "$saved_ip" ]; then
                    echo "$new_ip" >"$CONFIG_FILE"
                fi
                break
            fi
            attempt=$((attempt + 1))
        done
    fi

    if [ -z "$ip_to_use" ]; then
        notify_error "Не вдалося знайти камеру в мережі після $MAX_SCAN_ATTEMPTS спроб автопошуку."
        exit 1
    fi

    generate_mpv_input_conf

    exec mpv --rtsp-transport=tcp --profile=low-latency \
        --no-fullscreen --autofit=90%x90% \
        --input-conf="$CONFIG_DIR/mpv-input.conf" \
        --title="Камера" "rtsp://$ip_to_use:$RTSP_PORT/"
fi
```

Key changes from the previous version: `SCRIPT_DIR` (computed from
`BASH_SOURCE`) is removed entirely; in its place is `CONFIG_DIR` (an XDG path)
for user data, and hardcoded constants `PTZ_SCRIPT`/`WS_DISCOVER_SCRIPT`
for the package's internal files; a `SETTINGS_FILE` is added, sourced after
the `RTSP_PORT`/`DEFAULT_IP` defaults are set.

- [ ] **Step 4: Run the tests, confirm they all pass**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: all 6 `PASS`, `Усі тести пройдено`

- [ ] **Step 5: Save the changes**

Committing will happen in Task 6 (the first commit after git init) — at this
step just confirm the files are saved to disk.

---

### Task 2: `ptz_move.sh` / `ptz_move.py` — VELOCITY as a CLI argument

**Files:**
- Modify: `ptz_move.sh` (entire file)
- Modify: `ptz_move.py` (the `VELOCITY` constant and the `main()` function)
- Test: `tests/fake_onvif_server.py` (new)
- Test: `tests/test_ptz_move.sh` (new)

- [ ] **Step 1: Write failing tests**

Create `tests/fake_onvif_server.py`:

```python
#!/usr/bin/env python3
"""Мінімальний HTTP-сервер для тестів ptz_move.py: приймає POST і зберігає тіло."""
import http.server
import sys

capture_file = sys.argv[1]
port = int(sys.argv[2])


class Handler(http.server.BaseHTTPRequestHandler):
    def do_POST(self):
        length = int(self.headers.get("Content-Length", 0))
        body = self.rfile.read(length).decode("utf-8")
        with open(capture_file, "a") as f:
            f.write(body + "\n---\n")
        self.send_response(200)
        self.end_headers()
        self.wfile.write(b"<ok/>")

    def log_message(self, format, *args):
        pass


http.server.HTTPServer(("127.0.0.1", port), Handler).serve_forever()
```

Create `tests/test_ptz_move.sh`:

```bash
#!/usr/bin/env bash
# Тести для ptz_move.py: перевіряють, що аргумент velocity реально долітає
# в тіло ONVIF-запиту, через фейковий HTTP-сервер (без реальної камери).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0
PORT=18899

start_server() {
    local capture="$1"
    python3 "$PROJECT_DIR/tests/fake_onvif_server.py" "$capture" "$PORT" &
    SERVER_PID=$!
    sleep 0.3
}

stop_server() {
    kill "$SERVER_PID" 2>/dev/null
    wait "$SERVER_PID" 2>/dev/null
}

test_explicit_velocity_argument_is_used() {
    local capture; capture="$(mktemp)"
    start_server "$capture"

    python3 "$PROJECT_DIR/ptz_move.py" 127.0.0.1 "$PORT" PROFILE_000 left 0.05 0.9 >/dev/null 2>&1

    stop_server

    if grep -q 'x="-0.9"' "$capture"; then
        echo "PASS: явно переданий velocity потрапляє в тіло запиту"
    else
        echo "FAIL: явно переданий velocity не знайдено в тілі запиту"
        cat "$capture"
        FAILURES=$((FAILURES + 1))
    fi
    rm -f "$capture"
}

test_default_velocity_used_when_omitted() {
    local capture; capture="$(mktemp)"
    start_server "$capture"

    python3 "$PROJECT_DIR/ptz_move.py" 127.0.0.1 "$PORT" PROFILE_000 left 0.05 >/dev/null 2>&1

    stop_server

    if grep -q 'x="-0.7"' "$capture"; then
        echo "PASS: дефолтний velocity (0.7) використовується, якщо аргумент не переданий"
    else
        echo "FAIL: дефолтний velocity не знайдено в тілі запиту"
        cat "$capture"
        FAILURES=$((FAILURES + 1))
    fi
    rm -f "$capture"
}

test_explicit_velocity_argument_is_used
test_default_velocity_used_when_omitted

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

- [ ] **Step 2: Run the tests, confirm they fail**

Run: `bash tests/test_ptz_move.sh`
Expected: FAIL for both tests — the current `ptz_move.py` only accepts 5
arguments (`usage: ... [duration_s]`, `sys.exit(2)` error on a 6th
argument) and always uses the hardcoded `VELOCITY = 0.7`

- [ ] **Step 3: Update ptz_move.py**

In `ptz_move.py`, replace:

```python
VELOCITY = 0.7
```

with:

```python
DEFAULT_VELOCITY = 0.7
```

And replace the `main()` function:

```python
def main():
    if len(sys.argv) < 5:
        print("usage: ptz_move.py <ip> <onvif_port> <profile_token> <left|right|up|down> [duration_s]",
              file=sys.stderr)
        sys.exit(2)

    ip, port, profile, direction = sys.argv[1:5]
    duration = float(sys.argv[5]) if len(sys.argv) > 5 else 0.3

    dx, dy = DIRECTIONS[direction]
    move_body = MOVE_TEMPLATE.format(profile=profile, x=dx * VELOCITY, y=dy * VELOCITY)
    stop_body = STOP_TEMPLATE.format(profile=profile)

    try:
        send(ip, port, move_body)
        time.sleep(duration)
    finally:
        send(ip, port, stop_body)
```

with:

```python
def main():
    if len(sys.argv) < 5:
        print("usage: ptz_move.py <ip> <onvif_port> <profile_token> <left|right|up|down> [duration_s] [velocity]",
              file=sys.stderr)
        sys.exit(2)

    ip, port, profile, direction = sys.argv[1:5]
    duration = float(sys.argv[5]) if len(sys.argv) > 5 else 0.3
    velocity = float(sys.argv[6]) if len(sys.argv) > 6 else DEFAULT_VELOCITY

    dx, dy = DIRECTIONS[direction]
    move_body = MOVE_TEMPLATE.format(profile=profile, x=dx * velocity, y=dy * velocity)
    stop_body = STOP_TEMPLATE.format(profile=profile)

    try:
        send(ip, port, move_body)
        time.sleep(duration)
    finally:
        send(ip, port, stop_body)
```

- [ ] **Step 4: Rewrite ptz_move.sh**

Replace the full contents of `ptz_move.sh` with:

```bash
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

[ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"

ip="$(cat "$CONFIG_FILE" 2>/dev/null)"
[ -z "$ip" ] && exit 0

python3 "$PTZ_MOVE_PY" "$ip" "$ONVIF_PORT" "$PROFILE_TOKEN" "$1" "$STEP" "$VELOCITY" 2>/dev/null
```

- [ ] **Step 5: Run the tests, confirm they all pass**

Run: `bash tests/test_ptz_move.sh`
Expected: both `PASS`, `Усі тести пройдено`

- [ ] **Step 6: Save the changes**

Committing will happen in Task 6 — confirm the files are saved to disk.

---

### Task 3: `bind_keys.sh` / `config/bind_keys.lua` — CONFIG_DIR via script-opts

**Files:**
- Modify: `bind_keys.sh` (entire file)
- Modify: `config/bind_keys.lua` (only the first lines that define the path)
- Test: `tests/verify_bind_keys.sh` (new, a smoke test via mpv IPC)

- [ ] **Step 1: Rewrite bind_keys.sh**

Replace the full contents of `bind_keys.sh` with:

```bash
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
```

- [ ] **Step 2: Update config/bind_keys.lua**

In `config/bind_keys.lua`, replace the opening lines (from `local utils =
require("mp.utils")` through `local KEYBINDINGS_FILE = utils.join_path(SCRIPT_DIR,
"keybindings.conf")` inclusive — this is the definition of `script_directory()`
and the two variables):

```lua
local utils = require("mp.utils")

local function script_directory()
    local source = debug.getinfo(1, "S").source
    if source:sub(1, 1) == "@" then
        source = source:sub(2)
    end
    return source:match("(.*/)") or "./"
end

local SCRIPT_DIR = script_directory()
local KEYBINDINGS_FILE = utils.join_path(SCRIPT_DIR, "keybindings.conf")
```

with:

```lua
local utils = require("mp.utils")

local CONFIG_DIR = mp.get_opt("bindkeys-config_dir") or ""
local KEYBINDINGS_FILE = utils.join_path(CONFIG_DIR, "keybindings.conf")
```

The rest of the file (the state machine: `read_current_bindings`, `write_bindings`,
`handle_candidate`, `handle_skip`, `advance`, `finish`, the `CANDIDATE_KEYS`
list, and the `mp.add_forced_key_binding` registration) stays unchanged.

- [ ] **Step 3: Write and run a smoke test via mpv IPC**

Create `tests/verify_bind_keys.sh`:

```bash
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
```

Run: `bash tests/verify_bind_keys.sh`
Expected: `PASS: bind_keys.lua коректно записав keybindings.conf через
--script-opts config_dir` and `Усі перевірки bind_keys.lua пройдено`. If
`FAIL: Lua-помилка в лозі mpv` appears — it means `mp.get_opt("bindkeys-config_dir")`
isn't finding what `bind_keys.sh`/the test passes via `--script-opts`; check
that the option name (`bindkeys-config_dir`) matches in both places.

If `mpv` prints a warning like `Warning: ... Unknown property`
or the IPC connection fails to establish (socket not ready yet) — increase
the `sleep 1` before the first `send` to `sleep 2`.

- [ ] **Step 4: Save the changes**

Committing will happen in Task 6 — confirm the files are saved to disk.

---

### Task 4: PKGBUILD, .desktop, LICENSE; remove install.sh/Install.desktop

**Files:**
- Create: `PKGBUILD`
- Create: `onvif-ptz-viewer.desktop`
- Create: `LICENSE`
- Delete: `install.sh`
- Delete: `Install.desktop`

- [ ] **Step 1: Create LICENSE**

Create `LICENSE`:

```
MIT License

Copyright (c) 2026 onvif-ptz-viewer contributors

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

- [ ] **Step 2: Create onvif-ptz-viewer.desktop**

Create `onvif-ptz-viewer.desktop`:

```ini
[Desktop Entry]
Name=Камера
Comment=Перегляд RTSP-камери
Type=Application
Exec=camera-viewer
Icon=camera-web
Terminal=false
Categories=AudioVideo;Video;
```

- [ ] **Step 3: Create PKGBUILD**

Create `PKGBUILD`:

```bash
pkgname=onvif-ptz-viewer-git
pkgver=r1.0000000
pkgrel=1
pkgdesc="Перегляд ONVIF/RTSP-камери з автопошуком і PTZ-керуванням через mpv"
arch=('any')
url="https://example.com/onvif-ptz-viewer"
license=('MIT')
depends=('mpv' 'python' 'libnotify' 'xdg-user-dirs')
makedepends=('git')
provides=('onvif-ptz-viewer')
conflicts=('onvif-ptz-viewer')
source=("$pkgname::git+file:///home/m1ddler/Проекти/camera-viewer")
sha256sums=('SKIP')

pkgver() {
    cd "$pkgname"
    printf "r%s.%s" "$(git rev-list --count HEAD)" "$(git rev-parse --short HEAD)"
}

package() {
    cd "$pkgname"

    install -Dm755 camera-viewer.sh "$pkgdir/usr/bin/camera-viewer"
    install -Dm755 bind_keys.sh "$pkgdir/usr/bin/camera-viewer-bind-keys"

    install -Dm755 ptz_move.sh "$pkgdir/usr/lib/onvif-ptz-viewer/ptz_move.sh"
    install -Dm755 ptz_move.py "$pkgdir/usr/lib/onvif-ptz-viewer/ptz_move.py"
    install -Dm755 ws_discover_camera.py "$pkgdir/usr/lib/onvif-ptz-viewer/ws_discover_camera.py"
    install -Dm644 config/bind_keys.lua "$pkgdir/usr/lib/onvif-ptz-viewer/bind_keys.lua"

    install -Dm644 onvif-ptz-viewer.desktop "$pkgdir/usr/share/applications/onvif-ptz-viewer.desktop"
    install -Dm644 LICENSE "$pkgdir/usr/share/licenses/$pkgname/LICENSE"
}
```

Note: `pkgver=r1.0000000` is the standard placeholder value for
`-git` packages; `makepkg` overwrites it with the real result of the
`pkgver()` function on the first build (Task 7). This isn't an overlooked
placeholder but a documented idiom for AUR VCS packages. The `url` field
contains a temporary link — it gets replaced with the real one only when
the repository is published (out of scope for this plan), and it has no
effect on a local build.

- [ ] **Step 4: Check PKGBUILD syntax**

Run: `bash -n PKGBUILD`
Expected: no output (PKGBUILD is a valid bash script; `makepkg` sources
it as such)

- [ ] **Step 5: Delete install.sh and Install.desktop**

Run: `rm install.sh Install.desktop`

- [ ] **Step 6: Save the changes**

Committing will happen in Task 6 — confirm the files are saved to disk, and that
`install.sh`/`Install.desktop` are indeed gone (`ls install.sh Install.desktop`
should return "No such file or directory").

---

### Task 5: Update README.md

**Files:**
- Modify: `README.md` (full content replacement)

- [ ] **Step 1: Replace README.md**

Replace the full contents of `README.md` with:

```markdown
# camera-viewer

Перегляд RTSP-камери з автопошуком по мережі (ONVIF WS-Discovery + TCP-скан як резерв) та керуванням PTZ через бокові кнопки миші й колесо.

## Встановлення

Пакет поки не опублікований на AUR — збирається локально через `makepkg`:

```
git clone /шлях/до/репозиторію onvif-ptz-viewer
cd onvif-ptz-viewer
makepkg -si
```

`makepkg -si` збирає пакет `onvif-ptz-viewer-git` і встановлює його разом із
залежностями (`mpv`, `python`, `libnotify`, `xdg-user-dirs`) через `pacman`.
Після встановлення програма "Камера" з'являється в меню програм — так само,
як будь-яка інша встановлена через pacman програма (можна закріпити на
панелі завдань).

Видалення — звичайний `pacman -R onvif-ptz-viewer-git`. Особисті налаштування
в `~/.config/onvif-ptz-viewer/` при цьому не видаляються.

## Як це працює

- **`camera-viewer`** — головний виконуваний файл. Читає збережену IP камери
  (`~/.config/onvif-ptz-viewer/ip.conf`), перевіряє з'єднання на порту 554.
  Якщо не вдалося — шукає камеру через ONVIF WS-Discovery, а якщо й це не
  спрацювало — через пряме сканування порту 554 по підмережі. Знайдену нову
  IP записує в конфіг. Після 3 невдалих спроб автопошуку показує сповіщення
  про помилку і завершується.
- Відео відкривається через `mpv` (RTSP over TCP, профіль `low-latency`).
- **`ptz_move.sh` / `ptz_move.py`** (внутрішні, не запускаються напряму)
  — надсилають ONVIF `ContinuousMove`+`Stop` на камеру для повороту/нахилу.
- Прив'язки миші (`~/.config/onvif-ptz-viewer/mpv-input.conf`) генеруються
  автоматично при кожному запуску `camera-viewer`:
  - бокові кнопки миші → панорама ліво/право
  - колесо миші → нахил вгору/вниз

## Файли

| Файл (у репозиторії) | Куди встановлюється | Призначення |
|---|---|---|
| `camera-viewer.sh` | `/usr/bin/camera-viewer` | запуск перегляду камери |
| `bind_keys.sh` | `/usr/bin/camera-viewer-bind-keys` | інтерактивна прив'язка PTZ-клавіш |
| `ptz_move.py`, `ptz_move.sh` | `/usr/lib/onvif-ptz-viewer/` | керування PTZ (внутрішні) |
| `ws_discover_camera.py` | `/usr/lib/onvif-ptz-viewer/` | ONVIF-автопошук камери в мережі (внутрішній) |
| `config/bind_keys.lua` | `/usr/lib/onvif-ptz-viewer/bind_keys.lua` | Lua-скрипт для mpv, режим прив'язки клавіш |
| `onvif-ptz-viewer.desktop` | `/usr/share/applications/` | запис у меню програм |
| `LICENSE` | `/usr/share/licenses/onvif-ptz-viewer-git/` | текст ліцензії MIT |
| — | `~/.config/onvif-ptz-viewer/config` | налаштування камери (IP, порти, швидкість) — редагується вручну |
| — | `~/.config/onvif-ptz-viewer/ip.conf` | збережена IP-адреса камери (оновлюється автоматично) |
| — | `~/.config/onvif-ptz-viewer/keybindings.conf` | прив'язки PTZ-клавіш (генерується `camera-viewer-bind-keys`) |
| — | `~/.config/onvif-ptz-viewer/mpv-input.conf` | прив'язки миші (перегенерується автоматично, не редагувати вручну) |

## Налаштування під іншу камеру

Якщо камера інша — створіть (або відредагуйте) файл
`~/.config/onvif-ptz-viewer/config`:

```bash
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

Можна вказати лише ті параметри, які відрізняються від дефолтних — решта
підставиться автоматично. `PROFILE_TOKEN` дізнається через ONVIF
`GetProfiles`. `VELOCITY` — швидкість повороту, `STEP` — тривалість руху на
один клік/скрол.

## Зміна прив'язок PTZ-клавіш

За замовчуванням: бокові кнопки миші — панорама ліво/право, колесо — нахил
вгору/вниз. Щоб призначити інші клавіші чи кнопки миші:

```
camera-viewer-bind-keys
```

Скрипт відкриє вікно mpv і по черзі попросить натиснути клавішу для кожного з 4
напрямків (LEFT, RIGHT, UP, DOWN) — можна призначити кнопки й колесо миші, стрілки, пробіл, F1–F12, літери або цифри. Enter або Esc — лишити поточну прив'язку без
змін. Якщо натиснута клавіша вже зайнята під іншим напрямком у цьому ж запуску —
з'явиться попередження і можна буде натиснути іншу. Результат зберігається в
`~/.config/onvif-ptz-viewer/keybindings.conf` і застосовується з наступного
запуску `camera-viewer`.

## Відомі обмеження

- Аудіо відсутнє: у камери є мікрофон і заявлена підтримка кодеків (G711/AAC) через ONVIF, але жодної аудіоконфігурації в прошивці не створено, а стандартний ONVIF дозволяє лише редагувати вже існуючі конфігурації, не створювати нові. Отримати звук через ONVIF/RTSP на цій моделі не вдалося.
- `RelativeMove` (ONVIF) камера ігнорує (приймає команду, але не рухається) — тому PTZ реалізований через `ContinuousMove` + `Stop` з фіксованою тривалістю.
```

- [ ] **Step 2: Save the changes**

Committing will happen in Task 6 — confirm the file is saved to disk.

---

### Task 6: Initialize the git repository

**Files:**
- Create: `.gitignore`

- [ ] **Step 1: Create .gitignore**

Create `.gitignore`:

```
.claude/
*.pkg.tar.zst
pkg/
src/
```

(`.claude/` — local tool state, not part of the project;
`*.pkg.tar.zst`, `pkg/`, `src/` — `makepkg` artifacts, which Task 7
will generate in a separate build folder, but are ignored here too just in case).

- [ ] **Step 2: Initialize the repository and make the first commit**

Run:
```bash
git init
git add -A
git commit -m "Initial commit: ONVIF/RTSP camera viewer with PTZ control"
```

- [ ] **Step 3: Verify the result**

Run: `git log --oneline` — expect a single commit with the message above
Run: `git status` — expect `nothing to commit, working tree clean`
Run: `git ls-files | grep -c .claude` — expect `0` (the `.claude/` folder did not
end up in the repository)

---

### Task 7: Local package build and inspection (without installing)

**Files:** none (only building and inspection, in a separate temporary folder)

- [ ] **Step 1: Verify build tools are available**

Run: `command -v makepkg namcap`
Expected: both paths found. **If something is missing — stop and
inform the user** that it needs to be installed (`sudo pacman -S --needed
base-devel namcap`), rather than installing it yourself without confirmation
(installing system packages is an action that should be taken deliberately,
not automatically in the background of this step).

- [ ] **Step 2: Run namcap on PKGBUILD**

Run:
```bash
cd /home/m1ddler/Проекти/camera-viewer
namcap PKGBUILD
```
Expected: any warnings should concern only non-critical matters
(e.g., the absence of `arch`-specific nuances for `arch=('any')` —
expected for a script-based package). If `namcap` reports a missing
dependency or a broken `package()` structure — fix it before moving on.

- [ ] **Step 3: Build the package in a clean temporary folder**

Run:
```bash
mkdir -p /tmp/onvif-ptz-viewer-build
cp /home/m1ddler/Проекти/camera-viewer/PKGBUILD /tmp/onvif-ptz-viewer-build/
cd /tmp/onvif-ptz-viewer-build
makepkg -f
```
Expected: the build finishes with the message `==> Finished making:
onvif-ptz-viewer-git ...` and a file `onvif-ptz-viewer-git-*.pkg.tar.zst` in
this folder. If `makepkg` fails during the git clone step (`source=()`) —
check that `/home/m1ddler/Проекти/camera-viewer` is indeed a git repository
with a commit (Task 6 must be completed first).

- [ ] **Step 4: Run namcap on the built package**

Run: `namcap onvif-ptz-viewer-git-*.pkg.tar.zst` (from the same folder)
Expected: no critical warnings (permissions, missing deps)

- [ ] **Step 5: Verify the package's file layout**

Run: `pacman -Qlp onvif-ptz-viewer-git-*.pkg.tar.zst`
Expected: the list includes exactly these paths (order may differ):
```
/usr/bin/
/usr/bin/camera-viewer
/usr/bin/camera-viewer-bind-keys
/usr/lib/onvif-ptz-viewer/
/usr/lib/onvif-ptz-viewer/ptz_move.sh
/usr/lib/onvif-ptz-viewer/ptz_move.py
/usr/lib/onvif-ptz-viewer/ws_discover_camera.py
/usr/lib/onvif-ptz-viewer/bind_keys.lua
/usr/share/applications/
/usr/share/applications/onvif-ptz-viewer.desktop
/usr/share/licenses/onvif-ptz-viewer-git/
/usr/share/licenses/onvif-ptz-viewer-git/LICENSE
```
If anything is missing or extra — cross-check against `package()` in
`PKGBUILD` (Task 4).

- [ ] **Step 6: Remove the temporary build folder**

Run: `rm -rf /tmp/onvif-ptz-viewer-build`

(Do not delete the `.pkg.tar.zst` package itself, in case the user wants
to install it manually in Task 8 — it can be rebuilt with the command above
again; it's cheap and deterministic.)

---

### Task 8: Manual final verification (for the user)

Requires `sudo` (to install the package) and a real camera on the network — not
automated.

- [ ] **Step 1: Install the package**

Run: `sudo pacman -U /tmp/onvif-ptz-viewer-build/onvif-ptz-viewer-git-*.pkg.tar.zst`
(if the folder from Task 7 has already been removed — rebuild it: `mkdir -p
/tmp/onvif-ptz-viewer-build && cp PKGBUILD /tmp/onvif-ptz-viewer-build/ && cd
/tmp/onvif-ptz-viewer-build && makepkg -f`, then `sudo pacman -U
onvif-ptz-viewer-git-*.pkg.tar.zst`)

- [ ] **Step 2: Verify it appears in the application menu**

Open the desktop's application menu, find "Камера", confirm it
appears with an icon, and try pinning it to the taskbar.

- [ ] **Step 3: (if needed) Create `~/.config/onvif-ptz-viewer/config`**

If the camera differs from the default (`192.168.10.3:554`,
`ONVIF_PORT=8899`, `PROFILE_000`) — create the file following the README example.

- [ ] **Step 4: Verify it works**

Launch "Камера" from the menu (or `camera-viewer` from the terminal), confirm
it connects to the real camera. Run `camera-viewer-bind-keys`,
verify key binding and PTZ movement.
</content>
