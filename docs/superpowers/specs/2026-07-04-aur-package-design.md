# AUR package for camera-viewer

Date: 2026-07-04

## Problem

The project is currently distributed as a "portable folder" (`install.sh`
installs dependencies and places a `.desktop` shortcut on the desktop, all
paths are computed relative to the location of the scripts themselves). This
doesn't integrate with the Arch Linux package system: there's no entry in the
application menu like other installed programs (for example, OpenRGB),
updating/removal isn't managed by `pacman`, and changing parameters for a
different camera requires editing constants directly in the script text.

The goal is to prepare the project for distribution as a regular Arch package
(AUR), installed via `pacman`/`makepkg`, appearing in the application menu,
and allowing itself to be pinned to the taskbar just like any other installed
program.

## Scope of this cycle

**Doing now:**
- Refactor the project to an FHS layout (fixed system paths instead of
  `SCRIPT_DIR`-relative ones).
- Extract hardcoded camera parameters (`RTSP_PORT`, `DEFAULT_IP`,
  `ONVIF_PORT`, `PROFILE_TOKEN`, `VELOCITY`, `STEP`) into a user config
  file.
- Write a `PKGBUILD` (VCS package, source — local git repository).
- Initialize a local git repository directly in the current project
  directory (`/home/m1ddler/Проекти/camera-viewer`), with a first commit of
  all files.
- Remove `install.sh`/`Install.desktop` (fully replaced by the package).
- Local build verification (`makepkg`, `namcap`, review of the package's
  file layout) and installation via `pacman -U` on this machine.

**Explicitly out of scope for this cycle** (a separate, deliberate step
later, once the user is ready):
- Creating a public git host (GitHub or other) and pushing the code there.
- Registering on aur.archlinux.org and submitting the AUR package itself.
- Replacing `source=()` in the PKGBUILD from a local path to a public URL.

These steps are actions visible to other people (publishing code, creating a
public account/package), so they are performed by the user separately and
deliberately, not as part of this automated cycle.

## Package name and identification

- **Package name:** `onvif-ptz-viewer-git` (the `-git` suffix is the AUR
  convention for VCS packages that always build from a fresh `HEAD`).
- Verified via AUR search: no package with this name (or with the name
  `camera-viewer`) exists; there is a thematically similar `onvifviewer`, but
  no name conflict.
- `provides=('onvif-ptz-viewer')`, `conflicts=('onvif-ptz-viewer')` — so
  that a non-`-git` version can be released in the future under the shorter
  name without a conflict.
- **License:** MIT. A `LICENSE` file (standard MIT license text, year 2026,
  author — repository owner) is added to the project root.

## Architecture: file layout (FHS)

### Packaged (installed by `pacman`, read-only):

| Path | Derived from | Purpose |
|---|---|---|
| `/usr/bin/camera-viewer` | `camera-viewer.sh` | main executable, without the `.sh` extension (Arch convention) |
| `/usr/bin/camera-viewer-bind-keys` | `bind_keys.sh` | interactive key binding; a longer name to avoid conflicts with other packages due to the overly generic name `bind-keys` |
| `/usr/lib/onvif-ptz-viewer/ptz_move.sh` | `ptz_move.sh` | internal helper, invoked from `mpv-input.conf`, not run directly by the user |
| `/usr/lib/onvif-ptz-viewer/ptz_move.py` | `ptz_move.py` | internal helper |
| `/usr/lib/onvif-ptz-viewer/ws_discover_camera.py` | `ws_discover_camera.py` | internal helper |
| `/usr/lib/onvif-ptz-viewer/bind_keys.lua` | `config/bind_keys.lua` | internal helper for mpv |
| `/usr/share/applications/onvif-ptz-viewer.desktop` | new file (replaces the generation in `install.sh`) | application menu entry; from there the user pins the program to the taskbar |
| `/usr/share/licenses/onvif-ptz-viewer-git/LICENSE` | new file | MIT license text |

### Not packaged (created by user data at runtime, `pacman` doesn't touch it):

| Path | Derived from | Purpose |
|---|---|---|
| `~/.config/onvif-ptz-viewer/config` | new hardcoded constants | `RTSP_PORT`, `DEFAULT_IP`, `ONVIF_PORT`, `PROFILE_TOKEN`, `VELOCITY`, `STEP` |
| `~/.config/onvif-ptz-viewer/ip.conf` | `config/ip.conf` | saved camera IP |
| `~/.config/onvif-ptz-viewer/keybindings.conf` | `config/keybindings.conf` | PTZ key bindings |
| `~/.config/onvif-ptz-viewer/mpv-input.conf` | `config/mpv-input.conf` | generated on every launch of `camera-viewer` |

### Removed entirely:

- `install.sh`
- `Install.desktop`
- Portable mode ("copy the folder anywhere") — the README no longer
  describes this installation method; the only official path is via the
  package.

## Data flow (configuration)

All components compute `CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"`
independently (standard XDG Base Directory approach), except for the Lua
script, which receives this path explicitly from the bash wrapper (to avoid
duplicating the XDG logic in two languages):

1. **`camera-viewer`**: computes `CONFIG_DIR`, runs `mkdir -p`, sets
   defaults (`RTSP_PORT=554`, `DEFAULT_IP=192.168.10.3`), sources
   `$CONFIG_DIR/config` if present (overriding the defaults). The path to
   `ptz_move.sh` is a hardcoded constant
   `PTZ_SCRIPT="/usr/lib/onvif-ptz-viewer/ptz_move.sh"` (no longer
   `$SCRIPT_DIR`-relative). `generate_mpv_input_conf()` reads
   `$CONFIG_DIR/keybindings.conf`, writes `$CONFIG_DIR/mpv-input.conf`, same
   as before, just with the new path root.

2. **`camera-viewer-bind-keys`**: computes the same `CONFIG_DIR`, invokes
   `mpv --idle --force-window --script-opts=bindkeys-config_dir="$CONFIG_DIR"
   --script=/usr/lib/onvif-ptz-viewer/bind_keys.lua`.

3. **`bind_keys.lua`**: instead of computing the path to its own directory
   itself (as it does now), reads the passed-in path via
   `mp.get_opt("bindkeys-config_dir")`, using it as `KEYBINDINGS_FILE`. The
   rest of the logic (state machine, list of candidate keys, conflict
   handling, skip via Enter/Esc) is unchanged.

4. **`ptz_move.sh`**: computes `CONFIG_DIR`, sets defaults
   (`ONVIF_PORT=8899`, `PROFILE_TOKEN=PROFILE_000`, `STEP=0.15`,
   `VELOCITY=0.7`), sources `$CONFIG_DIR/config` if present, reads
   `$CONFIG_DIR/ip.conf`, invokes:
   ```
   python3 /usr/lib/onvif-ptz-viewer/ptz_move.py "$ip" "$ONVIF_PORT" \
       "$PROFILE_TOKEN" "$1" "$STEP" "$VELOCITY"
   ```
   (a new 6th argument, `VELOCITY`, has been added, which wasn't there
   before).

5. **`ptz_move.py`**: the `VELOCITY = 0.7` constant is removed; in its
   place is a 6th positional command-line argument, optional, defaulting to
   `0.7` if not passed (for backward compatibility when the script is
   invoked manually without the 6th argument — doesn't break `usage`).

## Format of `~/.config/onvif-ptz-viewer/config`

A flat, bash-sourceable file (the same style already used in
`keybindings.conf`, but here it's a direct `source`, not line-by-line
parsing, since the values here are arbitrary strings/numbers, not a
constrained set of directions):

```bash
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

`camera-viewer` and `ptz_move.sh` do `[ -f "$CONFIG_DIR/config" ] && source
"$CONFIG_DIR/config"` **after** setting the defaults — the file may contain
only some of the parameters, the rest remain at their defaults. The file is
never written automatically by any script — the user edits (or creates) it
manually for their camera, following the example in the README.

## PKGBUILD

```bash
pkgname=onvif-ptz-viewer-git
pkgver=r1.0000000
pkgrel=1
pkgdesc="Перегляд ONVIF/RTSP-камери з автопошуком і PTZ-керуванням через mpv"
arch=('any')
url="https://github.com/PLACEHOLDER/onvif-ptz-viewer"  # замінити перед публікацією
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

The `url` in the example above is a placeholder that needs to be replaced
with the real link as soon as the repository is published (out of scope for
this cycle); until then, the field has no effect on the local build.

## `.desktop` file (new file `onvif-ptz-viewer.desktop`)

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

`Exec=camera-viewer` will work immediately after the package is installed,
because `/usr/bin` is always in `PATH` — unlike the current `install.sh`,
which wrote the absolute path to a specific copy of the folder.

## Error handling

| Situation | Behavior |
|---|---|
| `~/.config/onvif-ptz-viewer/config` is missing | Fully functional on defaults (same as currently for `keybindings.conf`) |
| A broken line in `config` (syntactically invalid bash) | `source` will return an error on stderr for that line, but won't abort script execution (`set -u` doesn't catch bash syntax errors — this is an acceptable risk for a file that the user edits by hand, unlike the machine-generated `keybindings.conf`) |
| `~/.config/onvif-ptz-viewer/` doesn't exist on first run | `mkdir -p` creates it automatically, same as now |
| Package removed (`pacman -R`) | User files in `~/.config/onvif-ptz-viewer/` are **not removed** (standard pacman behavior for XDG configs outside `/etc`) |

## Testing

- **Existing bash tests** (`tests/test_generate_mpv_input_conf.sh`) are
  adapted: instead of substituting `SCRIPT_DIR`, the tests substitute
  `CONFIG_DIR` and the new hardcoded constant `PTZ_SCRIPT` (we extract it
  into a variable at the top of the file specifically for this, rather than
  a literal string inside the function — so the tests can override it the
  same way `KEYBINDINGS_FILE` is overridden now).
- **PKGBUILD syntax check:** `namcap PKGBUILD` (the standard Arch linter,
  catches typical mistakes: missing dependencies, incorrect permissions,
  wrong paths).
- **Real build:** `makepkg -si` in a clean build directory; verify the file
  layout via `makepkg --packagelist` and the package contents via `pacman
  -Qlp onvif-ptz-viewer-git-*.pkg.tar.zst` — cross-check against the list of
  paths above.
- **Namcap on the installed package:** `namcap
  onvif-ptz-viewer-git-*.pkg.tar.zst` — catches issues with file
  permissions and dependencies that `namcap PKGBUILD` might have missed.
- **Manual E2E check (unavoidable, as with Task 6 from the previous
  feature):** install the package (`pacman -U`), verify that "Камера"
  appears in the application menu, launch it, confirm it works with a real
  camera, check `camera-viewer-bind-keys`.

## Risks and trade-offs

- **Publishing to AUR is a separate step, not part of this cycle.** The
  PKGBUILD with a local `source=()` is fully functional for `makepkg -si`
  already; switching to a public URL is a one-line change, once the user is
  ready.
- **`pkgver()` without tags** generates versions like `r15.a1b2c3d` instead
  of human-readable `1.2.0` — a standard, acceptable trade-off for `-git`
  packages without formal releases; not a problem, since we're not changing
  this practice later unless needed.
- **Extending `ptz_move.py`'s CLI (new argument)** — a minimal, necessary
  change to move `VELOCITY` from a constant into the config; the default
  value preserves backward compatibility when invoked manually with fewer
  arguments.
