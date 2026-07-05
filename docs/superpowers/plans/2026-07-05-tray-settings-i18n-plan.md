# Tray Settings Dialog and UI Localization Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a "Settings" entry to the tray context menu for picking the UI language (Ukrainian/English) and editing camera parameters, and localize every user-facing string across bash, Lua, and Python into both languages.

**Architecture:** A new `LANG_UI` key (`uk`/`en`) is added to the existing `~/.config/onvif-ptz-viewer/config`. Each runtime (bash, Lua inside mpv, Python/PyQt6) resolves its own per-file string table from that key — no gettext, no new dependencies. The tray's Settings dialog reads/writes the same config file (preserving unknown lines) and retranslates its own menu live on save.

**Tech Stack:** bash, Lua (mpv scripting), Python 3 / PyQt6.

**Spec:** `docs/superpowers/specs/2026-07-05-settings-i18n-design.md`

---

## Task 1: `camera-viewer.sh` — language-aware messages

**Files:**
- Modify: `camera-viewer.sh`
- Test: `tests/test_generate_mpv_input_conf.sh`

- [ ] **Step 1: Write the failing tests**

Open `tests/test_generate_mpv_input_conf.sh`. Replace the final block:

```bash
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

with:

```bash
test_resolve_messages_uk_by_default() {
    LANG_UI="uk"
    resolve_messages
    assert_eq "Камера" "${MSG[mpv_title]}" "LANG_UI=uk обирає українські рядки"
}

test_resolve_messages_en() {
    LANG_UI="en"
    resolve_messages
    assert_eq "Camera" "${MSG[mpv_title]}" "LANG_UI=en обирає англійські рядки"
}

test_resolve_messages_unknown_falls_back_to_uk() {
    LANG_UI="fr"
    resolve_messages
    assert_eq "Камера" "${MSG[mpv_title]}" "невідома LANG_UI повертається до української"
}

test_defaults_when_no_keybindings_file
test_override_from_keybindings_file
test_invalid_direction_falls_back_to_default
test_no_trailing_newline_last_line_processed
test_last_line_wins_on_duplicate_direction
test_resolve_messages_uk_by_default
test_resolve_messages_en
test_resolve_messages_unknown_falls_back_to_uk

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

- [ ] **Step 2: Run the tests to verify they fail**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: the 5 pre-existing tests print `PASS`, then stderr shows `bash:
resolve_messages: command not found` followed by the script aborting with
`MSG: unbound variable` (triggered by `set -u` on the first
`${MSG[mpv_title]}` reference) — exit code 1, the remaining two new tests
and the final summary never print. This confirms `resolve_messages` doesn't
exist yet.

- [ ] **Step 3: Implement `LANG_UI` and message tables**

In `camera-viewer.sh`, replace:

```bash
RTSP_PORT=554
DEFAULT_IP="192.168.10.3"
CONFIG_FILE="$CONFIG_DIR/ip.conf"
KEYBINDINGS_FILE="$CONFIG_DIR/keybindings.conf"
SETTINGS_FILE="$CONFIG_DIR/config"
MAX_SCAN_ATTEMPTS=3
SCAN_TIMEOUT=0.3
CONNECT_TIMEOUT=2
WS_DISCOVER_TIMEOUT=1.5
```

with:

```bash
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

resolve_messages() {
    case "${LANG_UI:-uk}" in
        en) declare -g -n MSG=MSG_EN ;;
        *)  declare -g -n MSG=MSG_UK ;;
    esac
}
```

Then replace:

```bash
notify_error() {
    local msg="$1"
    notify-send -u critical "Камера" "$msg" 2>/dev/null
    echo "$msg" >&2
}
```

with:

```bash
notify_error() {
    local msg="$1"
    notify-send -u critical "${MSG[notify_title]}" "$msg" 2>/dev/null
    echo "$msg" >&2
}
```

Then replace:

```bash
    mkdir -p "$CONFIG_DIR"
    [ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"
    saved_ip=""
```

with:

```bash
    mkdir -p "$CONFIG_DIR"
    [ -f "$SETTINGS_FILE" ] && source "$SETTINGS_FILE"
    resolve_messages
    saved_ip=""
```

Then replace:

```bash
        notify_error "Не вдалося знайти камеру в мережі після $MAX_SCAN_ATTEMPTS спроб автопошуку."
```

with:

```bash
        notify_error "${MSG[scan_failed]}"
```

Then replace:

```bash
        --title="Камера" "rtsp://$ip_to_use:$RTSP_PORT/"
```

with:

```bash
        --title="${MSG[mpv_title]}" "rtsp://$ip_to_use:$RTSP_PORT/"
```

- [ ] **Step 4: Run the tests to verify they pass**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: `Усі тести пройдено`, no `FAIL` lines.

- [ ] **Step 5: Commit**

```bash
git add camera-viewer.sh tests/test_generate_mpv_input_conf.sh
git commit -m "feat(camera-viewer): add uk/en message tables selected by LANG_UI"
```

---

## Task 2: `bind_keys.sh` — language-aware messages and mpv option

**Files:**
- Modify: `bind_keys.sh`
- Test: Create `tests/test_bind_keys_sh.sh`

- [ ] **Step 1: Write the failing test file**

Create `tests/test_bind_keys_sh.sh`:

```bash
#!/usr/bin/env bash
# Тести для bind_keys.sh (без реального mpv).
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
    output="$(timeout 2 bash -c "source '$PROJECT_DIR/bind_keys.sh'; declare -F resolve_messages >/dev/null && echo FUNCTIONS_LOADED")"
    assert_eq "FUNCTIONS_LOADED" "$output" "source не запускає основну логіку, функції доступні"
}

test_source_does_not_run_main_logic

source "$PROJECT_DIR/bind_keys.sh"

test_resolve_messages_uk_by_default() {
    LANG_UI="uk"
    resolve_messages
    assert_eq "Прив'язка клавіш PTZ" "${MSG[mpv_title]}" "LANG_UI=uk обирає українські рядки"
}

test_resolve_messages_en() {
    LANG_UI="en"
    resolve_messages
    assert_eq "PTZ Key Binding" "${MSG[mpv_title]}" "LANG_UI=en обирає англійські рядки"
}

test_resolve_messages_unknown_falls_back_to_uk() {
    LANG_UI="fr"
    resolve_messages
    assert_eq "Прив'язка клавіш PTZ" "${MSG[mpv_title]}" "невідома LANG_UI повертається до української"
}

test_resolve_messages_uk_by_default
test_resolve_messages_en
test_resolve_messages_unknown_falls_back_to_uk

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

- [ ] **Step 2: Run a narrow check to verify it fails**

`bind_keys.sh` isn't guarded yet — its body runs unconditionally on
`source`, and since `mpv` and `/usr/lib/onvif-ptz-viewer/bind_keys.lua` are
already installed on this machine, sourcing it for real would `exec` mpv
and replace the calling shell. Do **not** run the whole test file yet.
Instead, run just the isolated subshell check (mirrors what
`test_source_does_not_run_main_logic` does internally), bounded by
`timeout` so any accidentally-launched `mpv` is killed automatically:

Run: `timeout 3 bash -c "source '$(pwd)/bind_keys.sh'; declare -F resolve_messages >/dev/null && echo FUNCTIONS_LOADED || echo NOT_LOADED"`
Expected: `NOT_LOADED`, or no output at all if `mpv` launched and the
`timeout` killed the subshell before reaching the `declare -F` check either
way — confirms the guard and `resolve_messages` don't exist yet.

- [ ] **Step 3: Implement the `BASH_SOURCE` guard and message tables**

Replace the entire contents of `bind_keys.sh` with:

```bash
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
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash tests/test_bind_keys_sh.sh`
Expected: `Усі тести пройдено`, no `FAIL` lines.

- [ ] **Step 5: Commit**

```bash
git add bind_keys.sh tests/test_bind_keys_sh.sh
git commit -m "feat(bind-keys): add uk/en message tables and pass language to mpv"
```

---

## Task 3: `config/bind_keys.lua` — localized OSD messages

**Files:**
- Modify: `config/bind_keys.lua`
- Modify: `tests/verify_bind_keys.sh`

- [ ] **Step 1: Extend the smoke test to check both languages**

Replace the entire contents of `tests/verify_bind_keys.sh` with:

```bash
#!/usr/bin/env bash
# Смоук-тест для config/bind_keys.lua: симулює натискання клавіш через mpv IPC,
# без фізичної участі й без реальної камери. Перевіряє механізм передачі
# config_dir/lang через --script-opts і що OSD-повідомлення виводяться
# потрібною мовою (bind_keys.lua дублює їх у mpv-лог через mp.msg.info).
set -u

PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
FAILURES=0

run_check() {
    local lang="$1" expected_saved="$2"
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

    echo "PASS ($lang): bind_keys.lua коректно записав keybindings.conf і вивів '$expected_saved'"
    rm -rf "$tmpdir"
}

run_check "uk" "Прив'язки збережено у"
run_check "en" "Bindings saved to"

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES перевірок провалено"
    exit 1
fi
echo "Усі перевірки bind_keys.lua пройдено"
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `bash tests/verify_bind_keys.sh`
Expected: `FAIL (en): у лозі mpv немає повідомлення 'Bindings saved to'` — the
Lua script doesn't read `bindkeys-lang` or log to `mp.msg.info` yet, so the
log only ever contains the Ukrainian OSD text (which isn't logged either,
so even the `uk` check fails the same way). Both `run_check` calls should
report `FAIL`.

- [ ] **Step 3: Implement the `STRINGS` table and `show()` helper**

Replace the entire contents of `config/bind_keys.lua` with:

```lua
-- bind_keys.lua: інтерактивна прив'язка PTZ-клавіш через натискання.
local utils = require("mp.utils")

local CONFIG_DIR = mp.get_opt("bindkeys-config_dir") or ""
local KEYBINDINGS_FILE = utils.join_path(CONFIG_DIR, "keybindings.conf")

local STRINGS = {
    uk = {
        write_error = "Помилка запису %s: %s",
        saved = "Прив'язки збережено у %s",
        key_used = "Клавіша '%s' вже зайнята під %s. Натисни іншу.",
        press_key = "Натисни клавішу для %s (Enter/Esc — лишити '%s')",
    },
    en = {
        write_error = "Error writing %s: %s",
        saved = "Bindings saved to %s",
        key_used = "Key '%s' is already used for %s. Press another one.",
        press_key = "Press a key for %s (Enter/Esc to keep '%s')",
    },
}
local L = STRINGS[mp.get_opt("bindkeys-lang")] or STRINGS.uk

local function show(text, duration)
    mp.msg.info(text)
    mp.osd_message(text, duration)
end

local DIRECTIONS = {"left", "right", "up", "down"}

local DEFAULT_KEY_FOR = {
    left = "MBTN_BACK",
    right = "MBTN_FORWARD",
    up = "WHEEL_UP",
    down = "WHEEL_DOWN",
}

local CANDIDATE_KEYS = {
    "MBTN_LEFT", "MBTN_MID", "MBTN_RIGHT", "MBTN_BACK", "MBTN_FORWARD",
    "WHEEL_UP", "WHEEL_DOWN", "WHEEL_LEFT", "WHEEL_RIGHT",
    "SPACE", "LEFT", "RIGHT", "UP", "DOWN",
    "F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12",
    "a", "b", "c", "d", "e", "f", "g", "h", "i", "j", "k", "l", "m",
    "n", "o", "p", "q", "r", "s", "t", "u", "v", "w", "x", "y", "z",
    "0", "1", "2", "3", "4", "5", "6", "7", "8", "9",
}

local function read_current_bindings()
    local key_for = {}
    for dir, key in pairs(DEFAULT_KEY_FOR) do
        key_for[dir] = key
    end

    local file = io.open(KEYBINDINGS_FILE, "r")
    if file then
        for line in file:lines() do
            local key, dir = line:match("^(%S+)=(%a+)$")
            if key and dir and DEFAULT_KEY_FOR[dir] then
                key_for[dir] = key
            end
        end
        file:close()
    end

    return key_for
end

local function write_bindings(key_for)
    local file, err = io.open(KEYBINDINGS_FILE, "w")
    if not file then
        show(string.format(L.write_error, KEYBINDINGS_FILE, tostring(err)), 10)
        return false
    end

    for _, dir in ipairs(DIRECTIONS) do
        file:write(key_for[dir] .. "=" .. dir .. "\n")
    end
    file:close()
    return true
end

local current = read_current_bindings()
local assigned = {}
local step = 1

local function unbind_candidates()
    for _, key in ipairs(CANDIDATE_KEYS) do
        mp.remove_key_binding("bind_keys_" .. key)
    end
    mp.remove_key_binding("bind_keys_skip_enter")
    mp.remove_key_binding("bind_keys_skip_esc")
end

local function key_already_used(key)
    for dir, used_key in pairs(assigned) do
        if used_key == key then
            return dir
        end
    end
    return nil
end

local function finish()
    unbind_candidates()
    if write_bindings(assigned) then
        show(string.format(L.saved, KEYBINDINGS_FILE), 3)
        mp.add_timeout(3, function() mp.command("quit") end)
    end
end

local prompt_step

local function advance()
    step = step + 1
    if step > #DIRECTIONS then
        finish()
    else
        prompt_step()
    end
end

local function handle_candidate(key)
    local dir = DIRECTIONS[step]
    local conflict_dir = key_already_used(key)
    if conflict_dir then
        show(string.format(L.key_used, key, conflict_dir:upper()), 3)
        return
    end
    assigned[dir] = key
    advance()
end

local function handle_skip()
    local dir = DIRECTIONS[step]
    assigned[dir] = current[dir]
    advance()
end

prompt_step = function()
    local dir = DIRECTIONS[step]
    show(string.format(L.press_key, dir:upper(), current[dir]), 30)
end

for _, key in ipairs(CANDIDATE_KEYS) do
    mp.add_forced_key_binding(key, "bind_keys_" .. key, function()
        handle_candidate(key)
    end)
end
mp.add_forced_key_binding("ENTER", "bind_keys_skip_enter", handle_skip)
mp.add_forced_key_binding("ESC", "bind_keys_skip_esc", handle_skip)

prompt_step()
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `bash tests/verify_bind_keys.sh`
Expected: `PASS (uk): ...`, `PASS (en): ...`, then `Усі перевірки bind_keys.lua пройдено`.

- [ ] **Step 5: Commit**

```bash
git add config/bind_keys.lua tests/verify_bind_keys.sh
git commit -m "feat(bind-keys-lua): localize OSD messages via bindkeys-lang option"
```

---

## Task 4: `camera-viewer-tray.py` — config read/write and IP validation

**Files:**
- Modify: `camera-viewer-tray.py`
- Test: Create `tests/test_tray_config.py`

- [ ] **Step 1: Write the failing test file**

Create `tests/test_tray_config.py`:

```python
#!/usr/bin/env python3
"""Тести для read_config/write_config/is_valid_ipv4 у camera-viewer-tray.py."""
import importlib.util
import shutil
import sys
import tempfile
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent.parent

spec = importlib.util.spec_from_file_location(
    "camera_viewer_tray", PROJECT_DIR / "camera-viewer-tray.py"
)
tray = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tray)

FAILURES = 0


def assert_eq(expected, actual, msg):
    global FAILURES
    if expected != actual:
        print(f"FAIL: {msg} (очікував: {expected!r}, отримав: {actual!r})")
        FAILURES += 1
    else:
        print(f"PASS: {msg}")


def with_tmp_config(func):
    tmpdir = tempfile.mkdtemp()
    tray.CONFIG_DIR = Path(tmpdir)
    tray.CONFIG_FILE = Path(tmpdir) / "config"
    try:
        func()
    finally:
        shutil.rmtree(tmpdir)


def test_read_config_defaults_when_missing():
    def run():
        values = tray.read_config()
        assert_eq(tray.DEFAULTS, values, "дефолти, коли config відсутній")
    with_tmp_config(run)


def test_read_config_overrides_known_keys():
    def run():
        tray.CONFIG_FILE.write_text("LANG_UI=en\nDEFAULT_IP=10.0.0.5\n")
        values = tray.read_config()
        assert_eq("en", values["LANG_UI"], "LANG_UI зчитується з config")
        assert_eq("10.0.0.5", values["DEFAULT_IP"], "DEFAULT_IP зчитується з config")
        assert_eq("554", values["RTSP_PORT"], "RTSP_PORT лишається дефолтним")
    with_tmp_config(run)


def test_read_config_falls_back_on_invalid_lang():
    def run():
        tray.CONFIG_FILE.write_text("LANG_UI=fr\n")
        values = tray.read_config()
        assert_eq("uk", values["LANG_UI"], "невідома LANG_UI повертається до uk")
    with_tmp_config(run)


def test_write_config_preserves_unknown_lines():
    def run():
        tray.CONFIG_FILE.write_text(
            "# коментар\nPROFILE_TOKEN=PROFILE_000\nRTSP_PORT=554\n"
        )
        values = dict(tray.DEFAULTS)
        values["RTSP_PORT"] = "8554"
        values["LANG_UI"] = "en"
        tray.write_config(values)

        content = tray.CONFIG_FILE.read_text()
        assert_eq(True, "# коментар" in content, "коментар збережено")
        assert_eq(True, "PROFILE_TOKEN=PROFILE_000" in content, "PROFILE_TOKEN збережено")
        assert_eq(True, "RTSP_PORT=8554" in content, "RTSP_PORT оновлено")
        assert_eq(True, "LANG_UI=en" in content, "LANG_UI додано, якого не було")
    with_tmp_config(run)


def test_is_valid_ipv4():
    assert_eq(True, tray.is_valid_ipv4("192.168.10.3"), "коректна IPv4")
    assert_eq(False, tray.is_valid_ipv4("192.168.10"), "замало октетів")
    assert_eq(False, tray.is_valid_ipv4("192.168.10.999"), "октет за межами 0-255")
    assert_eq(False, tray.is_valid_ipv4("не IP"), "довільний текст")


test_read_config_defaults_when_missing()
test_read_config_overrides_known_keys()
test_read_config_falls_back_on_invalid_lang()
test_write_config_preserves_unknown_lines()
test_is_valid_ipv4()

if FAILURES:
    print(f"{FAILURES} тест(ів) провалено")
    sys.exit(1)
print("Усі тести пройдено")
```

- [ ] **Step 2: Run the test to verify it fails**

Run: `python3 tests/test_tray_config.py`
Expected: `AttributeError: module 'camera_viewer_tray' has no attribute 'read_config'`

- [ ] **Step 3: Implement the config helpers**

In `camera-viewer-tray.py`, replace:

```python
CHECK_STATUS_SCRIPT = "/usr/lib/onvif-ptz-viewer/check-status.sh"
POLL_INTERVAL_MS = 30_000
```

with:

```python
CHECK_STATUS_SCRIPT = "/usr/lib/onvif-ptz-viewer/check-status.sh"
POLL_INTERVAL_MS = 30_000

CONFIG_DIR = Path(os.environ.get("XDG_CONFIG_HOME", str(Path.home() / ".config"))) / "onvif-ptz-viewer"
CONFIG_FILE = CONFIG_DIR / "config"

DEFAULTS = {
    "LANG_UI": "uk",
    "DEFAULT_IP": "192.168.10.3",
    "RTSP_PORT": "554",
    "ONVIF_PORT": "8899",
    "VELOCITY": "0.7",
    "STEP": "0.15",
}
MANAGED_KEYS = list(DEFAULTS.keys())

IP_RE = re.compile(r"^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$")


def is_valid_ipv4(value):
    match = IP_RE.match(value)
    if not match:
        return False
    return all(0 <= int(octet) <= 255 for octet in match.groups())


def read_config():
    values = dict(DEFAULTS)
    if CONFIG_FILE.exists():
        for line in CONFIG_FILE.read_text().splitlines():
            stripped = line.strip()
            if not stripped or stripped.startswith("#") or "=" not in stripped:
                continue
            key, _, value = stripped.partition("=")
            key = key.strip()
            if key in DEFAULTS:
                values[key] = value.strip()
    if values["LANG_UI"] not in ("uk", "en"):
        values["LANG_UI"] = "uk"
    return values


def write_config(values):
    CONFIG_DIR.mkdir(parents=True, exist_ok=True)
    lines = CONFIG_FILE.read_text().splitlines() if CONFIG_FILE.exists() else []
    written = set()
    result = []
    for line in lines:
        stripped = line.strip()
        if "=" in stripped and not stripped.startswith("#"):
            key = stripped.split("=", 1)[0].strip()
            if key in MANAGED_KEYS:
                result.append(f"{key}={values[key]}")
                written.add(key)
                continue
        result.append(line)
    for key in MANAGED_KEYS:
        if key not in written:
            result.append(f"{key}={values[key]}")
    CONFIG_FILE.write_text("\n".join(result) + "\n")
```

Also replace the top of the file:

```python
import subprocess
import sys
```

with:

```python
import os
import re
import subprocess
import sys
from pathlib import Path
```

- [ ] **Step 4: Run the test to verify it passes**

Run: `python3 tests/test_tray_config.py`
Expected: `Усі тести пройдено`, no `FAIL` lines.

- [ ] **Step 5: Commit**

```bash
git add camera-viewer-tray.py tests/test_tray_config.py
git commit -m "feat(tray): add config read/write helpers and IP validation"
```

---

## Task 5: `camera-viewer-tray.py` — Settings dialog and live retranslation

**Files:**
- Modify: `camera-viewer-tray.py`

- [ ] **Step 1: Add the string tables and imports**

Replace:

```python
from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QAction, QBrush, QColor, QIcon, QPainter, QPen, QPixmap
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon
```

with:

```python
from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QAction, QBrush, QColor, QIcon, QPainter, QPen, QPixmap
from PyQt6.QtWidgets import (
    QApplication,
    QComboBox,
    QDialog,
    QDoubleSpinBox,
    QFormLayout,
    QHBoxLayout,
    QLineEdit,
    QMenu,
    QMessageBox,
    QPushButton,
    QSpinBox,
    QSystemTrayIcon,
    QVBoxLayout,
)
```

Then, directly after the `write_config()` function added in Task 4, insert:

```python
STRINGS = {
    "uk": {
        "tooltip_checking": "Камера: перевірка...",
        "tooltip_online": "Камера: онлайн",
        "tooltip_offline": "Камера: офлайн",
        "menu_settings": "Налаштування",
        "menu_camera": "Камера",
        "menu_bind_keys": "Прив'язати клавіші",
        "menu_quit": "Вийти",
        "settings_title": "Налаштування",
        "label_language": "Мова",
        "label_ip": "IP камери",
        "label_rtsp_port": "RTSP-порт",
        "label_onvif_port": "ONVIF-порт",
        "label_velocity": "Швидкість",
        "label_step": "Крок руху, с",
        "button_save": "Зберегти",
        "button_cancel": "Скасувати",
        "error_save_title": "Помилка",
        "error_save_body": "Не вдалося зберегти налаштування: {err}",
        "lang_uk": "Українська",
        "lang_en": "English",
    },
    "en": {
        "tooltip_checking": "Camera: checking...",
        "tooltip_online": "Camera: online",
        "tooltip_offline": "Camera: offline",
        "menu_settings": "Settings",
        "menu_camera": "Camera",
        "menu_bind_keys": "Bind Keys",
        "menu_quit": "Quit",
        "settings_title": "Settings",
        "label_language": "Language",
        "label_ip": "Camera IP",
        "label_rtsp_port": "RTSP port",
        "label_onvif_port": "ONVIF port",
        "label_velocity": "Speed",
        "label_step": "Move step, s",
        "button_save": "Save",
        "button_cancel": "Cancel",
        "error_save_title": "Error",
        "error_save_body": "Failed to save settings: {err}",
        "lang_uk": "Українська",
        "lang_en": "English",
    },
}


class SettingsDialog(QDialog):
    def __init__(self, config, lang, parent=None):
        super().__init__(parent)
        strings = STRINGS[lang]
        self.setWindowTitle(strings["settings_title"])

        self.lang_combo = QComboBox()
        self.lang_combo.addItem(strings["lang_uk"], "uk")
        self.lang_combo.addItem(strings["lang_en"], "en")
        self.lang_combo.setCurrentIndex(0 if config["LANG_UI"] == "uk" else 1)

        self.ip_edit = QLineEdit(config["DEFAULT_IP"])

        self.rtsp_spin = QSpinBox()
        self.rtsp_spin.setRange(1, 65535)
        self.rtsp_spin.setValue(int(config["RTSP_PORT"]))

        self.onvif_spin = QSpinBox()
        self.onvif_spin.setRange(1, 65535)
        self.onvif_spin.setValue(int(config["ONVIF_PORT"]))

        self.velocity_spin = QDoubleSpinBox()
        self.velocity_spin.setRange(0.0, 1.0)
        self.velocity_spin.setSingleStep(0.05)
        self.velocity_spin.setValue(float(config["VELOCITY"]))

        self.step_spin = QDoubleSpinBox()
        self.step_spin.setRange(0.0, 2.0)
        self.step_spin.setSingleStep(0.05)
        self.step_spin.setValue(float(config["STEP"]))

        self.save_button = QPushButton(strings["button_save"])
        self.save_button.clicked.connect(self.accept)
        cancel_button = QPushButton(strings["button_cancel"])
        cancel_button.clicked.connect(self.reject)

        form = QFormLayout()
        form.addRow(strings["label_language"], self.lang_combo)
        form.addRow(strings["label_ip"], self.ip_edit)
        form.addRow(strings["label_rtsp_port"], self.rtsp_spin)
        form.addRow(strings["label_onvif_port"], self.onvif_spin)
        form.addRow(strings["label_velocity"], self.velocity_spin)
        form.addRow(strings["label_step"], self.step_spin)

        buttons = QHBoxLayout()
        buttons.addWidget(self.save_button)
        buttons.addWidget(cancel_button)

        layout = QVBoxLayout()
        layout.addLayout(form)
        layout.addLayout(buttons)
        self.setLayout(layout)

        self.ip_edit.textChanged.connect(self._validate)
        self._validate()

    def _validate(self):
        valid = is_valid_ipv4(self.ip_edit.text())
        self.save_button.setEnabled(valid)
        self.ip_edit.setStyleSheet("" if valid else "background-color: #ffcccc;")

    def result_values(self):
        return {
            "LANG_UI": self.lang_combo.currentData(),
            "DEFAULT_IP": self.ip_edit.text(),
            "RTSP_PORT": str(self.rtsp_spin.value()),
            "ONVIF_PORT": str(self.onvif_spin.value()),
            "VELOCITY": str(self.velocity_spin.value()),
            "STEP": str(self.step_spin.value()),
        }
```

- [ ] **Step 2: Wire the Settings action and live retranslation into `main()`**

Replace the entire `main()` function with:

```python
def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)

    config = read_config()
    state = {"lang": config["LANG_UI"], "online": None}

    base_icon = QIcon.fromTheme("camera-web")
    online_icon = badge_icon(base_icon, "green")
    offline_icon = badge_icon(base_icon, "red")

    tray = QSystemTrayIcon(online_icon)

    menu = QMenu()

    settings_action = QAction()
    menu.addAction(settings_action)

    view_action = QAction()
    view_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer"]))
    menu.addAction(view_action)

    bind_action = QAction()
    bind_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer-bind-keys"]))
    menu.addAction(bind_action)

    menu.addSeparator()
    quit_action = QAction()
    quit_action.triggered.connect(app.quit)
    menu.addAction(quit_action)

    tray.setContextMenu(menu)

    def retranslate():
        strings = STRINGS[state["lang"]]
        settings_action.setText(strings["menu_settings"])
        view_action.setText(strings["menu_camera"])
        bind_action.setText(strings["menu_bind_keys"])
        quit_action.setText(strings["menu_quit"])
        if state["online"] is None:
            tray.setToolTip(strings["tooltip_checking"])
        elif state["online"]:
            tray.setToolTip(strings["tooltip_online"])
        else:
            tray.setToolTip(strings["tooltip_offline"])

    def open_settings():
        dialog = SettingsDialog(config, state["lang"])
        if dialog.exec():
            new_values = dialog.result_values()
            config.update(new_values)
            try:
                write_config(config)
            except OSError as err:
                strings = STRINGS[state["lang"]]
                QMessageBox.critical(
                    None, strings["error_save_title"], strings["error_save_body"].format(err=err)
                )
            state["lang"] = config["LANG_UI"]
            retranslate()

    settings_action.triggered.connect(open_settings)
    retranslate()

    def on_activated(reason):
        if reason == QSystemTrayIcon.ActivationReason.Trigger:
            subprocess.Popen(["camera-viewer"])

    tray.activated.connect(on_activated)
    tray.show()

    def update_status():
        state["online"] = check_status()
        tray.setIcon(online_icon if state["online"] else offline_icon)
        retranslate()

    timer = QTimer()
    timer.timeout.connect(update_status)
    timer.start(POLL_INTERVAL_MS)
    update_status()

    sys.exit(app.exec())
```

- [ ] **Step 3: Byte-compile check**

Run: `python3 -m py_compile camera-viewer-tray.py`
Expected: no output, exit code 0 (catches syntax errors before manual testing).

- [ ] **Step 4: Manual verification**

Run: `python3 camera-viewer-tray.py &`
- Right-click the tray icon; confirm the menu shows `Налаштування`, `Камера`,
  `Прив'язати клавіші`, `Вийти` in that order.
- Open `Налаштування`, switch the language dropdown to `English`, click
  `Save`. Confirm the tray menu and tooltip immediately switch to English
  (`Settings`, `Camera`, `Bind Keys`, `Quit`) without restarting the process.
- Reopen Settings, change the camera IP to an invalid value (e.g. `1.2.3`);
  confirm the Save button becomes disabled and the field is highlighted.
  Fix it back to a valid IP and confirm Save re-enables.
- Save again with a valid IP; run `cat ~/.config/onvif-ptz-viewer/config` and
  confirm `LANG_UI=en` and the new IP are present.
- Kill the tray process: `kill %1`.

- [ ] **Step 5: Commit**

```bash
git add camera-viewer-tray.py
git commit -m "feat(tray): add Settings dialog with live language switching"
```

---

## Task 6: `.desktop` files — English `Name`/`Comment`

**Files:**
- Modify: `onvif-ptz-viewer.desktop`
- Modify: `camera-viewer-tray.desktop`

- [ ] **Step 1: Add localized entries**

Replace the contents of `onvif-ptz-viewer.desktop`:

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

with:

```ini
[Desktop Entry]
Name=Камера
Name[en]=Camera
Comment=Перегляд RTSP-камери
Comment[en]=RTSP camera viewer
Type=Application
Exec=camera-viewer
Icon=camera-web
Terminal=false
Categories=AudioVideo;Video;
```

Replace the contents of `camera-viewer-tray.desktop`:

```ini
#!/usr/bin/env xdg-open
[Desktop Entry]
Type=Application
Name=Камера (трей)
Comment=Іконка статусу камери в системному треї
Exec=camera-viewer-tray
Icon=camera-web
X-GNOME-Autostart-enabled=true
```

with:

```ini
#!/usr/bin/env xdg-open
[Desktop Entry]
Type=Application
Name=Камера (трей)
Name[en]=Camera (tray)
Comment=Іконка статусу камери в системному треї
Comment[en]=Camera status icon in the system tray
Exec=camera-viewer-tray
Icon=camera-web
X-GNOME-Autostart-enabled=true
```

- [ ] **Step 2: Validate syntax**

Run: `desktop-file-validate onvif-ptz-viewer.desktop camera-viewer-tray.desktop`
Expected: no output (no errors). `desktop-file-validate` doesn't flag the
`#!/usr/bin/env xdg-open` shebang line in `camera-viewer-tray.desktop` — it's
treated as a comment, matching the file's current, already-valid state.

- [ ] **Step 3: Commit**

```bash
git add onvif-ptz-viewer.desktop camera-viewer-tray.desktop
git commit -m "feat(desktop): add English Name/Comment to .desktop entries"
```

---

## Task 7: Document `LANG_UI` and the Settings dialog in the README

**Files:**
- Modify: `README.md`
- Modify: `README.en.md`

- [ ] **Step 1: Update `README.md`**

Replace:

```
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

with:

```
LANG_UI=uk
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

Replace:

```
`VELOCITY` — швидкість повороту, `STEP` — тривалість руху на
один клік/скрол.

## Зміна прив'язок PTZ-клавіш
```

with:

```
`VELOCITY` — швидкість повороту, `STEP` — тривалість руху на
один клік/скрол. `LANG_UI` (`uk` або `en`) — мова інтерфейсу; зручніше
міняти через пункт `Налаштування` в треї (нижче), ніж редагувати файл
вручну.

## Налаштування через трей

Пункт `Налаштування` в контекстному меню трей-іконки відкриває вікно, де
можна змінити мову інтерфейсу (українська/English), IP камери, RTSP- та
ONVIF-порти, швидкість і крок PTZ — без ручного редагування файлу
конфігурації. Мова змінюється одразу в самому треї, без перезапуску;
IP/порти/швидкість застосовуються з наступного запуску `camera-viewer`.

## Зміна прив'язок PTZ-клавіш
```

- [ ] **Step 2: Update `README.en.md`**

Replace:

```
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

with:

```
LANG_UI=uk
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

Replace:

```
`VELOCITY` is the pan/tilt speed, `STEP` is how long
movement runs per click/scroll.

## Changing PTZ key bindings
```

with:

```
`VELOCITY` is the pan/tilt speed, `STEP` is how long
movement runs per click/scroll. `LANG_UI` (`uk` or `en`) is the UI
language — easier to change via the tray's `Settings` entry (below) than
by hand-editing the file.

## Settings via the tray

The `Settings` entry in the tray icon's context menu opens a dialog for
changing the UI language (Ukrainian/English), the camera IP, RTSP/ONVIF
ports, and PTZ speed/step — without hand-editing the config file. The
language switches immediately in the tray itself, with no restart needed;
the IP/ports/speed take effect the next time `camera-viewer` runs.

## Changing PTZ key bindings
```

- [ ] **Step 3: Commit**

```bash
git add README.md README.en.md
git commit -m "docs(readme): document LANG_UI and the tray Settings dialog"
```
