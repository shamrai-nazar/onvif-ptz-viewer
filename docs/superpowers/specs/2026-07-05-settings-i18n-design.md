# Tray settings dialog and UI localization (Ukrainian/English)

Date: 2026-07-05

## Problem

All user-facing text in the project (tray tooltip/menu, notification
messages, mpv window titles, key-binding prompts) is hardcoded in Ukrainian
across five separate runtimes: `camera-viewer.sh` (bash), `bind_keys.sh`
(bash), `config/bind_keys.lua` (Lua, embedded in mpv), `camera-viewer-tray.py`
(Python/PyQt6), and the two `.desktop` files. There is no way to switch the
UI language, and no way to change runtime parameters (camera IP, ports,
PTZ speed) without hand-editing `~/.config/onvif-ptz-viewer/config`.

The goal is to add a **Settings** entry to the tray menu that lets the user
pick a UI language (Ukrainian/English) and edit the existing camera
parameters through a small dialog, and to make the language choice apply
across all five components.

## Scope of this cycle

**Doing now:**
- New `LANG_UI` config key (`uk` default, or `en`), read by every
  user-facing script.
- Per-file translation string tables (no gettext — see Rejected alternative
  below).
- New `Налаштування`/`Settings` tray menu action opening a `QDialog` with
  fields for language, `DEFAULT_IP`, `RTSP_PORT`, `ONVIF_PORT`, `VELOCITY`,
  `STEP`.
- Live retranslation of the tray tooltip/menu when the language is changed
  and saved, without restarting the tray process.
- `Name[en]=`/`Comment[en]=` fields added to both `.desktop` files (a
  separate, session-locale-driven XDG mechanism, decoupled from `LANG_UI`).

**Explicitly out of scope:**
- `PROFILE_TOKEN` is not exposed in the Settings dialog (rarely changed,
  requires an external ONVIF client to discover — stays manual-edit-only).
- No support for languages beyond Ukrainian/English.
- No automated UI test for the `QDialog` itself (see Testing).

## Rejected alternative: GNU gettext

Considered `.po`/`.mo` catalogs with `gettext` (bash), Python's `gettext`
module, and a Lua gettext binding. Rejected because `config/bind_keys.lua`
runs embedded inside mpv's sandboxed Lua interpreter, which has no gettext
binding available — using it there would mean shelling out or reimplementing
lookup anyway. With only ~15 strings total across all components, per-file
dictionaries keyed by language give the same result with no new
dependencies and no build-time catalog compilation step in the `PKGBUILD`.

## Architecture: language storage and propagation

`LANG_UI` is stored as a new key in the existing
`~/.config/onvif-ptz-viewer/config` (the same file that already holds
`DEFAULT_IP`, `RTSP_PORT`, `ONVIF_PORT`, `PROFILE_TOKEN`, `VELOCITY`,
`STEP`). Default is `uk` when the key is absent or holds an unrecognized
value — existing installs keep working unchanged.

Each component resolves the language independently:

1. **`camera-viewer.sh`** and **`bind_keys.sh`** already `source
   $SETTINGS_FILE`. Each defines `MSG_UK`/`MSG_EN` associative arrays and
   binds `MSG` to the right one with `declare -n MSG=MSG_${LANG_UI^^}`
   (falling back to `MSG_UK` if `LANG_UI` isn't `uk`/`en`).
2. **`config/bind_keys.lua`** runs in a separate mpv process and cannot
   read the config file's bash syntax directly. `bind_keys.sh` passes the
   resolved language through the same `--script-opts` mechanism already
   used for `config_dir`: `--script-opts="bindkeys-config_dir=$CONFIG_DIR,bindkeys-lang=$LANG_UI"`.
   The Lua script does `local L = STRINGS[mp.get_opt("bindkeys-lang")] or STRINGS.uk`.
3. **`camera-viewer-tray.py`** parses `~/.config/onvif-ptz-viewer/config`
   itself with a minimal line-based `KEY=VALUE` parser (no shell
   invocation) — it doesn't run inside bash, so it can't `source` the file.

Direction names (`LEFT`/`RIGHT`/`UP`/`DOWN`) and all ONVIF/technical
identifiers are never translated.

## Settings dialog

A new `Налаштування`/`Settings` `QAction` is added as the first item in the
tray context menu (above the existing `Камера`/`Camera` action). It opens a
`QDialog` with:

| Field | Widget | Validation |
|---|---|---|
| Language | `QComboBox` (Українська / English) | — |
| Camera IP (`DEFAULT_IP`) | `QLineEdit` | must look like an IPv4 address |
| RTSP port | `QSpinBox` (1–65535) | — |
| ONVIF port | `QSpinBox` (1–65535) | — |
| Speed (`VELOCITY`) | `QDoubleSpinBox` (0.0–1.0, step 0.05) | — |
| Move step, s (`STEP`) | `QDoubleSpinBox` (0.0–2.0, step 0.05) | — |

Save/Cancel buttons, all labels translated per the current `L` dict in
`camera-viewer-tray.py`. While the IP field fails validation, the Save
button is disabled and the field is highlighted.

**Persisting changes:** read-modify-write on
`~/.config/onvif-ptz-viewer/config`:
- The file is read line by line; lines matching a known key
  (`LANG_UI`, `DEFAULT_IP`, `RTSP_PORT`, `ONVIF_PORT`, `VELOCITY`, `STEP`)
  are replaced in place with the new value.
- Known keys not yet present in the file are appended at the end.
- Any other line (comments, manually-added `PROFILE_TOKEN`, etc.) is left
  untouched and in its original position — the file stays a valid bash
  source file consumable by `camera-viewer.sh`/`bind_keys.sh` unchanged.

**Live update:** after a successful save, the tray process updates its
in-memory language immediately and calls a `retranslate_ui()` function that
re-sets the text of every menu action and the tooltip — no tray restart
needed. `DEFAULT_IP`/port/speed changes take effect for future
`camera-viewer`/`ptz_move` invocations; an already-running `mpv` window is
not affected (same behavior as existing keybinding changes).

## `.desktop` file localization

Independent of `LANG_UI` — driven by the desktop session's own locale, per
the XDG Desktop Entry spec:

`onvif-ptz-viewer.desktop`:
```ini
Name[en]=Camera
Comment[en]=RTSP camera viewer
```

`camera-viewer-tray.desktop`:
```ini
Name[en]=Camera (tray)
Comment[en]=Camera status icon in the system tray
```

## Error handling

| Situation | Behavior |
|---|---|
| `LANG_UI` absent from config | Falls back to `uk` everywhere |
| `LANG_UI` holds an unrecognized value | Falls back to `uk`, no error shown |
| Settings dialog: invalid IP | Save disabled, field highlighted, no write attempted |
| Config file unwritable (permissions) | Save shows an error dialog (translated), in-memory language still updates so the tray UI reflects the attempted choice, but a warning notes it wasn't persisted |

## Testing

- Extend existing bash tests (`tests/test_generate_mpv_input_conf.sh` and
  friends) with cases for `LANG_UI=uk`, `LANG_UI=en`, absent, and an
  unrecognized value, asserting the right `MSG` table is bound.
- New smoke test for `config/bind_keys.lua` (mirroring the existing
  `bind_keys.lua` smoke test) invoking mpv with
  `--script-opts=bindkeys-config_dir=...,bindkeys-lang=en` and asserting the
  OSD text is in English.
- Manual check of the `QDialog`: launch the tray, open Settings, switch
  language, confirm the menu/tooltip update live, save IP/port/speed
  changes and confirm they land correctly in `config` without disturbing
  unrelated lines. No automated UI test is written for the dialog itself —
  disproportionate effort for this feature's size.

## Risks and trade-offs

- **Per-file string tables duplicate the four-way split of runtimes.**
  Accepted trade-off given gettext's incompatibility with mpv's embedded
  Lua (see Rejected alternative) and the small (~15) string count.
- **`.desktop` localization and `LANG_UI` are two independent mechanisms**
  that can disagree (e.g. an English KDE session with `LANG_UI=uk`) — this
  matches standard desktop-entry practice and is expected, not a bug.
