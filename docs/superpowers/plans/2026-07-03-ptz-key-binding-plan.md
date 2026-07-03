# Перебіндинг PTZ-клавіш Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Дати змогу перепризначати 4 PTZ-клавіші (left/right/up/down), натискаючи фізичну кнопку/клавішу, замість редагування bash-коду.

**Architecture:** Новий конфіг `config/keybindings.conf` (формат `КЛАВІША=напрямок`) читає `camera-viewer.sh` при генерації `mpv-input.conf`; заповнює його новий Lua-скрипт `config/bind_keys.lua`, що виконується всередині mpv і послідовно ловить натискання для кожного з 4 напрямків; `bind_keys.sh` — тонка обгортка запуску.

**Tech Stack:** bash, Lua (mpv scripting API), mpv 0.41+.

**Спека:** `docs/superpowers/specs/2026-07-03-ptz-key-binding-design.md`

**Примітка щодо git:** проєкт не є git-репозиторієм — кроки "commit" у цьому плані замінені на "зберегти зміни" без git-команд.

---

## Файлова структура

| Файл | Дія | Відповідальність |
|---|---|---|
| `camera-viewer.sh` | Modify | Джерело-guard (щоб функції можна було тестувати без запуску камери) + читання `keybindings.conf` у `generate_mpv_input_conf()` |
| `config/bind_keys.lua` | Create | Стейт-машина прив'язки клавіш (виконується в mpv) |
| `bind_keys.sh` | Create | Тонка обгортка запуску `mpv --script=config/bind_keys.lua` |
| `tests/test_generate_mpv_input_conf.sh` | Create | Автотести bash-логіки читання конфігурації (без фізичної камери) |
| `README.md` | Modify | Документація нових файлів і як перебіндити клавіші |

---

### Task 1: Source-guard і змінна KEYBINDINGS_FILE у camera-viewer.sh

Без цього кроку `generate_mpv_input_conf()` неможливо протестувати ізольовано — `source camera-viewer.sh` одразу запускає пошук камери й `exec mpv`.

**Files:**
- Modify: `camera-viewer.sh:8` (додати змінну), `camera-viewer.sh:89-123` (обгорнути guard'ом)
- Test: `tests/test_generate_mpv_input_conf.sh` (новий)

- [ ] **Step 1: Написати тест, що провалиться**

Створити `tests/test_generate_mpv_input_conf.sh`:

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

Зробити виконуваним: `chmod +x tests/test_generate_mpv_input_conf.sh`

- [ ] **Step 2: Запустити тест, переконатись що провалюється**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: FAIL (порожній вивід або зависання до таймауту — `source` без guard'а запускає пошук камери/`exec mpv`, тому `FUNCTIONS_LOADED` не встигає надрукуватись за 2 секунди)

- [ ] **Step 3: Додати guard і змінну**

У `camera-viewer.sh` рядок 8 (`CONFIG_FILE="$SCRIPT_DIR/config/ip.conf"`) — додати одразу після:

```bash
KEYBINDINGS_FILE="$SCRIPT_DIR/config/keybindings.conf"
```

Замінити блок з рядка 89 (`saved_ip=""`) по рядок 123 (`--title="Камера" "rtsp://$ip_to_use:$RTSP_PORT/"`) на:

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

(Вся поведінка при прямому запуску лишається ідентичною — цей крок лише додає умову виконання.)

- [ ] **Step 4: Запустити тест, переконатись що проходить**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: `PASS: source не запускає основну логіку, функції доступні` і `Усі тести пройдено`

- [ ] **Step 5: Зберегти зміни**

Git-репозиторію немає — просто перевірити, що файли збережені на диску (нічого коммітити).

---

### Task 2: `generate_mpv_input_conf()` читає `config/keybindings.conf`

**Files:**
- Modify: `camera-viewer.sh:18-26` (тіло функції `generate_mpv_input_conf`)
- Test: `tests/test_generate_mpv_input_conf.sh` (додати 3 тест-кейси)

- [ ] **Step 1: Написати тести, що проваляться**

Замінити повний вміст `tests/test_generate_mpv_input_conf.sh` на:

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

- [ ] **Step 2: Запустити тести, переконатись що нові провалюються**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: `PASS` для `test_source_does_not_run_main_logic` і `test_defaults_when_no_keybindings_file` (поточна реалізація й так завжди пише дефолти), але `FAIL` для `test_override_from_keybindings_file` і `test_invalid_direction_falls_back_to_default` (функція поки що ігнорує `KEYBINDINGS_FILE` взагалі)

- [ ] **Step 3: Переписати `generate_mpv_input_conf()`**

Замінити тіло функції (`camera-viewer.sh:18-26`) на:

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

- [ ] **Step 4: Запустити тести, переконатись що всі проходять**

Run: `bash tests/test_generate_mpv_input_conf.sh`
Expected: усі 4 `PASS`, `Усі тести пройдено`

- [ ] **Step 5: Зберегти зміни**

Git-репозиторію немає — коміт не потрібен.

---

### Task 3: `config/bind_keys.lua` — стейт-машина прив'язки

Автотестів для логіки, що вимагає реального mpv-рантайму й фізичних натискань, немає (задокументовано в спеці). Автоматично перевіряється лише синтаксис через `luac`.

**Files:**
- Create: `config/bind_keys.lua`

- [ ] **Step 1: Написати скрипт**

Створити `config/bind_keys.lua`:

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

- [ ] **Step 2: Перевірити синтаксис**

Run: `luac -p config/bind_keys.lua`
Expected: без виводу (0 = валідний синтаксис)

- [ ] **Step 3: Зберегти зміни**

Git-репозиторію немає — коміт не потрібен.

---

### Task 4: `bind_keys.sh` — обгортка запуску

**Files:**
- Create: `bind_keys.sh`

- [ ] **Step 1: Написати скрипт**

Створити `bind_keys.sh`:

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

Зробити виконуваним: `chmod +x bind_keys.sh`

- [ ] **Step 2: Перевірити синтаксис і обробку помилок**

Run: `bash -n bind_keys.sh` — Expected: без виводу (валідний синтаксис)

Run: `LUA_SCRIPT_BACKUP=$(mktemp); mv config/bind_keys.lua "$LUA_SCRIPT_BACKUP"; ./bind_keys.sh; echo "exit=$?"; mv "$LUA_SCRIPT_BACKUP" config/bind_keys.lua`
Expected: `Помилка: не знайдено .../config/bind_keys.lua` в stderr, `exit=1`

- [ ] **Step 3: Зберегти зміни**

Git-репозиторію немає — коміт не потрібен.

---

### Task 5: Оновити README.md

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Додати рядки у таблицю "Файли"**

Додати після рядка `| config/mpv-input.conf | ... |`:

```markdown
| `bind_keys.sh` | інтерактивна прив'язка PTZ-клавіш (натисни кнопку, яку хочеш призначити) |
| `config/bind_keys.lua` | Lua-скрипт для mpv, що реалізує режим прив'язки клавіш |
| `config/keybindings.conf` | прив'язки клавіш PTZ (генерується `bind_keys.sh`; якщо відсутній — використовуються дефолти) |
```

- [ ] **Step 2: Додати підрозділ про перебіндинг**

Додати новий розділ перед `## Відомі обмеження`:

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

- [ ] **Step 3: Зберегти зміни**

Git-репозиторію немає — коміт не потрібен.

---

### Task 6: Ручна наскрізна перевірка

Апаратно залежний крок — вимагає фізичного втручання користувача (натискань клавіш) і не автоматизується.

**Files:** немає (лише перевірка)

- [ ] **Step 1: Перевірити повний цикл прив'язки**

Виконати `./bind_keys.sh`, пройти всі 4 напрямки, включно з:
- одним випадком "лишити як є" (натиснути Enter на якомусь напрямку);
- одним навмисним конфліктом (спробувати призначити ту саму клавішу двічі — переконатись, що з'являється попередження і другий напрямок не приймає її, поки не натиснути іншу).

- [ ] **Step 2: Перевірити вміст keybindings.conf**

Run: `cat config/keybindings.conf`
Expected: 4 рядки формату `КЛАВІША=напрямок`, що відповідають тому, що було натиснуто на Step 1

- [ ] **Step 3: Перевірити застосування в camera-viewer.sh**

Запустити `./camera-viewer.sh` (потребує доступної камери в мережі), перевірити:
Run: `cat config/mpv-input.conf`
Expected: рядки відповідають новим прив'язкам з `config/keybindings.conf`

- [ ] **Step 4: Перевірити реальний рух камери**

У відкритому перегляді камери натиснути кожну з нових клавіш/кнопок і переконатись, що камера рухається у відповідному напрямку (PTZ через `ptz_move.sh`/`ptz_move.py`).
