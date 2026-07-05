# PTZ Key Rebinding: Interactive Binding via Key Press

Date: 2026-07-03

## Problem

PTZ (pan/tilt) bindings are currently hardcoded in the `generate_mpv_input_conf()`
function (`camera-viewer.sh`): mouse side buttons → left/right, wheel → up/down. To
change them, you have to edit bash code. We need a way to (1) store bindings in a
separate config file, and (2) populate that file by pressing the physical
key/button, rather than typing the key name manually.

## Scope

Covers only the 4 existing PTZ movement directions: `left`, `right`, `up`, `down`
(as in `ptz_move.py`). Extending to other actions (zoom, presets) is out of
scope; if new actions appear, the config format (`KEY=direction`) won't need to
change — just add another direction to the candidate list in `bind_keys.lua`.

## Architecture

Three parts:

1. **`bind_keys.sh`** (new file, project root) — a thin launcher wrapper.
2. **`config/bind_keys.lua`** (new file) — the binding state machine, running
   inside a single mpv process.
3. **`camera-viewer.sh`** (change) — `generate_mpv_input_conf()` reads
   `config/keybindings.conf` instead of hardcoded values.

### `bind_keys.sh`

Checks for the presence of `mpv` and the file `config/bind_keys.lua`; otherwise
prints a message to stderr and exits with code 1. Launches:

```
mpv --idle --force-window --title="Прив'язка клавіш PTZ" \
    --script="$SCRIPT_DIR/config/bind_keys.lua"
```

No `notify-send` — this is an interactive terminal tool, not a background camera
launch (unlike `camera-viewer.sh`, here the user is already looking at the
terminal/mpv screen anyway).

### `config/bind_keys.lua`

A state machine that steps sequentially through the directions
`left → right → up → down`:

- For each direction, shows on the OSD: `Press a key for LEFT (Enter/Esc — leave
  as is)`.
- Registers handlers (`mp.add_forced_key_binding`) for a fixed list of candidate
  keys (below), plus `ENTER`/`ESC` separately as a signal to "leave the current
  value unchanged."
- On a candidate key press, checks for a conflict: whether this key is already
  assigned to another direction within the current run (table `assigned[direction]
  = key`). If so — an OSD warning ("This key is already taken by RIGHT") and it
  stays on the same direction, waiting for another key press.
- If there's no conflict — records the choice in `assigned`, moves on to the next
  direction.
- On `ENTER`/`ESC` — carries over into `assigned` the value that's already present
  for this direction in the current `config/keybindings.conf` (or the default, if
  the file doesn't exist or the direction is missing from it), then moves on.
- After the 4th direction: rewrites `config/keybindings.conf` entirely (all 4
  lines, including those left "as is") and calls `mp.command("quit")`.
- If writing to the file fails (permissions) — an `mp.osd_message` with the error
  is shown, and the script does **not** close automatically, so the user can see
  the problem and resolve it (e.g., directory permissions) without losing
  context.

**List of candidate keys** (verified against the actual output of
`mpv --input-keylist`, mpv version 0.41.0):

- Mouse: `MBTN_LEFT`, `MBTN_MID`, `MBTN_RIGHT`, `MBTN_BACK`, `MBTN_FORWARD`,
  `WHEEL_UP`, `WHEEL_DOWN`, `WHEEL_LEFT`, `WHEEL_RIGHT`
- Keyboard: letters `a`–`z`, digits `0`–`9`, `SPACE`, arrows `LEFT`/`RIGHT`/
  `UP`/`DOWN`, `F1`–`F12`

`ENTER` and `ESC` are reserved as the "leave as is" signal and are not part of
the candidate list for binding (pressing either of them is never assigned to a
direction).

### Change to `camera-viewer.sh`

`generate_mpv_input_conf()`:

1. Initializes defaults: `MBTN_BACK=left`, `MBTN_FORWARD=right`, `WHEEL_UP=up`,
   `WHEEL_DOWN=down` (current behavior, unchanged).
2. If `config/keybindings.conf` exists — parses lines in the format
   `KEY=direction`. A valid direction is one of `left/right/up/down`. Invalid or
   unrecognized lines are ignored (without aborting the script — `set -u` is
   already active, and the main camera view should not crash due to a broken key
   config).
3. Values from the file override the defaults for the corresponding directions;
   missing or invalid directions keep the default value.
4. Generates `config/mpv-input.conf` the same way as now (`KEY run
   "$ptz_script" "direction"` per line).

`config/keybindings.conf` — a data file written only by `bind_keys.lua`;
`camera-viewer.sh` only reads it.

## Format of `config/keybindings.conf`

```
MBTN_BACK=left
MBTN_FORWARD=right
WHEEL_UP=up
WHEEL_DOWN=down
```

The file is absent until the first run of `bind_keys.sh` — in that case
`camera-viewer.sh` operates entirely on defaults, as it does now.

## Error Handling (summary)

| Situation | Behavior |
|---|---|
| `mpv` not installed / `bind_keys.lua` missing | `bind_keys.sh`: message to stderr, exit code 1 |
| No write permission for `keybindings.conf` | `bind_keys.lua`: OSD error, script does not close |
| Key conflict within the same run | `bind_keys.lua`: OSD warning, re-prompts for the same direction |
| Broken/invalid line in `keybindings.conf` | `camera-viewer.sh`: line is ignored, default substituted for that direction |
| `keybindings.conf` missing | `camera-viewer.sh`: fully operates on defaults (current behavior) |

## Testing

An interactive tool that requires physically pressing keys — there are no
automated tests. Manual verification:

1. Run `bind_keys.sh`, go through all 4 directions, including:
   - the "leave as is" case (Enter on one of the directions);
   - the conflict case (deliberately assign the same key twice, confirm a
     warning appears and the second direction is not overwritten without a new
     key press).
2. Check the contents of `config/keybindings.conf` after completion.
3. Run `camera-viewer.sh`, verify the generated `config/mpv-input.conf` matches
   the new bindings.
4. Connect to a real camera and verify that PTZ moves according to the new keys.

## Note on git

The project directory is not a git repository (`git status` confirms the
absence of `.git`), so this document is not committed — it remains only a file
on disk.
