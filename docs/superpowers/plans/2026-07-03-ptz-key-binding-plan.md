# PTZ Key Rebinding Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Allow reassigning the 4 PTZ keys (left/right/up/down) by pressing a physical button/key, instead of editing bash code.

**Architecture:** A new config file `config/keybindings.conf` (format `KEY=direction`) is read by `camera-viewer.sh` when generating `mpv-input.conf`; it is populated by a new Lua script `config/bind_keys.lua`, which runs inside mpv and sequentially captures a keypress for each of the 4 directions; `bind_keys.sh` is a thin launcher wrapper.

**Tech Stack:** bash, Lua (mpv scripting API), mpv 0.41+.

**Spec:** `docs/superpowers/specs/2026-07-03-ptz-key-binding-design.md`

**Note on git:** the project is not a git repository — "commit" steps in this plan have been replaced with "save changes" without git commands.

---

## File Structure

| File | Action | Responsibility |
|---|---|---|
| `camera-viewer.sh` | Modify | Source-guard (so functions can be tested without launching the camera) + reading `keybindings.conf` in `generate_mpv_input_conf()` |
| `config/bind_keys.lua` | Create | Key-binding state machine (runs inside mpv) |
| `bind_keys.sh` | Create | Thin wrapper that launches `mpv --script=config/bind_keys.lua` |
| `tests/test_generate_mpv_input_conf.sh` | Create | Automated tests for the bash config-reading logic (no physical camera required) |
| `README.md` | Modify | Documentation of the new files and how to rebind keys |

---

### Task 1: Source-guard and KEYBINDINGS_FILE variable in camera-viewer.sh

Without this step, `generate_mpv_input_conf()` cannot be tested in isolation — `source camera-viewer.sh` immediately triggers camera discovery and `exec mpv`.

**Files:**
- Modify: `camera-viewer.sh:8` (add variable), `camera-viewer.sh:89-123` (wrap with guard)
- Test: `tests/test_generate_mpv_input_conf.sh` (new)

- [ ] **Step 1: Write a failing test**

Create `tests/test_generate_mpv_input_conf.sh`:

```bash
#!/usr/bin/env bash
# Тести для camera-viewer.sh (без фізичної камери/mpv).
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

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

Make it executable: `chmod +x tests/test_generate_mpv_input_conf.sh`

- [ ] **Step 2: Run the test, confirm it fails**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: FAIL (empty output or hangs until the timeout — `source` without a guard triggers camera discovery/`exec mpv`, so `FUNCTIONS_LOADED` doesn't get printed within 2 seconds)

- [ ] **Step 3: Add the guard and variable**

In `camera-viewer.sh` line 8 (`CONFIG_FILE="$SCRIPT_DIR/config/ip.conf"`) — add right after it:

```bash
KEYBINDINGS_FILE="$SCRIPT_DIR/config/keybindings.conf"
```

Replace the block from line 89 (`saved_ip=""`) through line 123 (`--title="Камера" "rtsp://$ip_to_use:$RTSP_PORT/"`) with:

```bash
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
        --input-conf="$SCRIPT_DIR/config/mpv-input.conf" \
        --title="Камера" "rtsp://$ip_to_use:$RTSP_PORT/"
fi
```

(All behavior for direct execution remains identical — this step only adds an execution condition.)

- [ ] **Step 4: Run the test, confirm it passes**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: `PASS: source не запускає основну логіку, функції доступні` and `Усі тести пройдено`

- [ ] **Step 5: Save changes**

There is no git repository — just verify the files are saved to disk (nothing to commit).

---

### Task 2: `generate_mpv_input_conf()` reads `config/keybindings.conf`

**Files:**
- Modify: `camera-viewer.sh:18-26` (body of the `generate_mpv_input_conf` function)
- Test: `tests/test_generate_mpv_input_conf.sh` (add 3 test cases)

- [ ] **Step 1: Write failing tests**

Replace the full contents of `tests/test_generate_mpv_input_conf.sh` with:

```bash
#!/usr/bin/env bash
# Тести для camera-viewer.sh (без фізичної камери/mpv).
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
    mkdir -p "$tmpdir/config"
    SCRIPT_DIR="$tmpdir"
    KEYBINDINGS_FILE="$tmpdir/config/keybindings.conf"
    rm -f "$KEYBINDINGS_FILE"

    generate_mpv_input_conf

    local content expected
    content="$(cat "$tmpdir/config/mpv-input.conf")"
    expected='MBTN_BACK run "'"$tmpdir"'/ptz_move.sh" "left"
MBTN_FORWARD run "'"$tmpdir"'/ptz_move.sh" "right"
WHEEL_UP run "'"$tmpdir"'/ptz_move.sh" "up"
WHEEL_DOWN run "'"$tmpdir"'/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "дефолтні прив'язки, коли keybindings.conf відсутній"
    rm -rf "$tmpdir"
}

test_override_from_keybindings_file() {
    local tmpdir; tmpdir="$(mktemp -d)"
    mkdir -p "$tmpdir/config"
    SCRIPT_DIR="$tmpdir"
    KEYBINDINGS_FILE="$tmpdir/config/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
a=left
b=right
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$tmpdir/config/mpv-input.conf")"
    expected='a run "'"$tmpdir"'/ptz_move.sh" "left"
b run "'"$tmpdir"'/ptz_move.sh" "right"
WHEEL_UP run "'"$tmpdir"'/ptz_move.sh" "up"
WHEEL_DOWN run "'"$tmpdir"'/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "часткове перевизначення з keybindings.conf, решта — дефолти"
    rm -rf "$tmpdir"
}

test_invalid_direction_falls_back_to_default() {
    local tmpdir; tmpdir="$(mktemp -d)"
    mkdir -p "$tmpdir/config"
    SCRIPT_DIR="$tmpdir"
    KEYBINDINGS_FILE="$tmpdir/config/keybindings.conf"
    cat > "$KEYBINDINGS_FILE" <<'EOF'
x=diagonal
c=up
EOF

    generate_mpv_input_conf

    local content expected
    content="$(cat "$tmpdir/config/mpv-input.conf")"
    expected='MBTN_BACK run "'"$tmpdir"'/ptz_move.sh" "left"
MBTN_FORWARD run "'"$tmpdir"'/ptz_move.sh" "right"
c run "'"$tmpdir"'/ptz_move.sh" "up"
WHEEL_DOWN run "'"$tmpdir"'/ptz_move.sh" "down"'

    assert_eq "$expected" "$content" "невалідний напрямок ігнорується, валідний рядок застосовується"
    rm -rf "$tmpdir"
}

test_defaults_when_no_keybindings_file
test_override_from_keybindings_file
test_invalid_direction_falls_back_to_default

if [ "$FAILURES" -gt 0 ]; then
    echo "$FAILURES тест(ів) провалено"
    exit 1
fi
echo "Усі тести пройдено"
```

- [ ] **Step 2: Run the tests, confirm the new ones fail**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: `PASS` for `test_source_does_not_run_main_logic` and `test_defaults_when_no_keybindings_file` (the current implementation always writes the defaults anyway), but `FAIL` for `test_override_from_keybindings_file` and `test_invalid_direction_falls_back_to_default` (the function currently ignores `KEYBINDINGS_FILE` entirely)

- [ ] **Step 3: Rewrite `generate_mpv_input_conf()`**

Replace the function body (`camera-viewer.sh:18-26`) with:

```bash
generate_mpv_input_conf() {
    local ptz_script="$SCRIPT_DIR/ptz_move.sh"
    local -A key_for=( [left]="MBTN_BACK" [right]="MBTN_FORWARD" [up]="WHEEL_UP" [down]="WHEEL_DOWN" )

    if [ -f "$KEYBINDINGS_FILE" ]; then
        local key dir
        while IFS='=' read -r key dir; do
            case "$dir" in
                left|right|up|down) key_for["$dir"]="$key" ;;
            esac
        done < "$KEYBINDINGS_FILE"
    fi

    {
        printf '%s run "%s" "left"\n' "${key_for[left]}" "$ptz_script"
        printf '%s run "%s" "right"\n' "${key_for[right]}" "$ptz_script"
        printf '%s run "%s" "up"\n' "${key_for[up]}" "$ptz_script"
        printf '%s run "%s" "down"\n' "${key_for[down]}" "$ptz_script"
    } > "$SCRIPT_DIR/config/mpv-input.conf"
}
```

- [ ] **Step 4: Run the tests, confirm all pass**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: all 4 `PASS`, `Усі тести пройдено`

- [ ] **Step 5: Save changes**

There is no git repository — no commit needed.

---

### Task 3: `config/bind_keys.lua` — key-binding state machine

There are no automated tests for the logic that requires a real mpv runtime and physical keypresses (documented in the spec). Only syntax is automatically verified, via `luac`.

**Files:**
- Create: `config/bind_keys.lua`

- [ ] **Step 1: Write the script**

Create `config/bind_keys.lua`:

```lua
-- bind_keys.lua: інтерактивна прив'язка PTZ-клавіш через натискання.
local utils = require("mp.utils")

local SCRIPT_DIR = mp.get_script_directory()
local KEYBINDINGS_FILE = utils.join_path(SCRIPT_DIR, "keybindings.conf")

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
        mp.osd_message("Помилка запису " .. KEYBINDINGS_FILE .. ": " .. tostring(err), 10)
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
        mp.osd_message("Прив'язки збережено у " .. KEYBINDINGS_FILE, 3)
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
        mp.osd_message("Клавіша '" .. key .. "' вже зайнята під " .. conflict_dir:upper() .. ". Натисни іншу.", 3)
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
    mp.osd_message(
        "Натисни клавішу для " .. dir:upper() ..
        " (Enter/Esc — лишити '" .. current[dir] .. "')", 30)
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

- [ ] **Step 2: Check syntax**

Run: `luac -p config/bind_keys.lua`
Expected: no output (0 = valid syntax)

- [ ] **Step 3: Save changes**

There is no git repository — no commit needed.

---

### Task 4: `bind_keys.sh` — launcher wrapper

**Files:**
- Create: `bind_keys.sh`

- [ ] **Step 1: Write the script**

Create `bind_keys.sh`:

```bash
#!/usr/bin/env bash
# Інтерактивна прив'язка PTZ-клавіш: натисни кнопку, яку хочеш призначити.
set -u

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LUA_SCRIPT="$SCRIPT_DIR/config/bind_keys.lua"

if ! command -v mpv >/dev/null 2>&1; then
    echo "Помилка: mpv не встановлено." >&2
    exit 1
fi

if [ ! -f "$LUA_SCRIPT" ]; then
    echo "Помилка: не знайдено $LUA_SCRIPT" >&2
    exit 1
fi

exec mpv --idle --force-window --title="Прив'язка клавіш PTZ" \
    --script="$LUA_SCRIPT"
```

Make it executable: `chmod +x bind_keys.sh`

- [ ] **Step 2: Check syntax and error handling**

Run: `bash -n bind_keys.sh` — Expected: no output (valid syntax)

Run: `LUA_SCRIPT_BACKUP=$(mktemp); mv config/bind_keys.lua "$LUA_SCRIPT_BACKUP"; ./bind_keys.sh; echo "exit=$?"; mv "$LUA_SCRIPT_BACKUP" config/bind_keys.lua`
Expected: `Помилка: не знайдено .../config/bind_keys.lua` on stderr, `exit=1`

- [ ] **Step 3: Save changes**

There is no git repository — no commit needed.

---

### Task 5: Update README.md

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Add rows to the "Files" table**

Add after the `| config/mpv-input.conf | ... |` row:

```markdown
| `bind_keys.sh` | інтерактивна прив'язка PTZ-клавіш (натисни кнопку, яку хочеш призначити) |
| `config/bind_keys.lua` | Lua-скрипт для mpv, що реалізує режим прив'язки клавіш |
| `config/keybindings.conf` | прив'язки клавіш PTZ (генерується `bind_keys.sh`; якщо відсутній — використовуються дефолти) |
```

- [ ] **Step 2: Add a subsection about rebinding**

Add a new section before `## Відомі обмеження`:

```markdown
## Зміна прив'язок PTZ-клавіш

За замовчуванням: бокові кнопки миші — панорама ліво/право, колесо — нахил
вгору/вниз. Щоб призначити інші клавіші чи кнопки миші:

```
./bind_keys.sh
```

Скрипт відкриє вікно mpv і по черзі попросить натиснути клавішу для кожного з 4
напрямків (LEFT, RIGHT, UP, DOWN). Enter або Esc — лишити поточну прив'язку без
змін. Якщо натиснута клавіша вже зайнята під іншим напрямком у цьому ж запуску —
з'явиться попередження і можна буде натиснути іншу. Результат зберігається в
`config/keybindings.conf` і застосовується з наступного запуску `camera-viewer.sh`.
```

- [ ] **Step 3: Save changes**

There is no git repository — no commit needed.

---

### Task 6: Manual end-to-end verification

Hardware-dependent step — requires physical user interaction (keypresses) and cannot be automated.

**Files:** none (verification only)

- [ ] **Step 1: Verify the full binding cycle**

Run `./bind_keys.sh`, go through all 4 directions, including:
- one "leave as is" case (press Enter on some direction);
- one deliberate conflict (try to assign the same key twice — confirm a warning appears and the second direction does not accept it until a different key is pressed).

- [ ] **Step 2: Verify the contents of keybindings.conf**

Run: `cat config/keybindings.conf`
Expected: 4 lines in the format `KEY=direction`, matching what was pressed in Step 1

- [ ] **Step 3: Verify application in camera-viewer.sh**

Run `./camera-viewer.sh` (requires a camera available on the network), verify:
Run: `cat config/mpv-input.conf`
Expected: lines match the new bindings from `config/keybindings.conf`

- [ ] **Step 4: Verify actual camera movement**

With the camera view open, press each of the new keys/buttons and confirm the camera moves in the corresponding direction (PTZ via `ptz_move.sh`/`ptz_move.py`).
