-- bind_keys.lua: інтерактивна прив'язка PTZ-клавіш через натискання.
local utils = require("mp.utils")

local CONFIG_DIR = mp.get_opt("bindkeys-config_dir") or ""
local KEYBINDINGS_FILE = utils.join_path(CONFIG_DIR, "keybindings.conf")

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
