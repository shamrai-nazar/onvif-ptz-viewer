# AUR-пакет для camera-viewer

Дата: 2026-07-04

## Проблема

Проєкт зараз розповсюджується як "портативна тека" (`install.sh` встановлює
залежності і кладе `.desktop`-ярлик на робочий стіл, всі шляхи обчислюються
відносно розташування самих скриптів). Це не інтегрується з системою пакетів
Arch Linux: немає запису в меню програм на кшталт інших встановлених програм
(наприклад, OpenRGB), оновлення/видалення не керується `pacman`, а зміна
параметрів під іншу камеру вимагає редагування констант прямо в тексті
скриптів.

Мета — підготувати проєкт до розповсюдження як звичайний Arch-пакет (AUR),
який встановлюється через `pacman`/`makepkg`, з'являється в меню програм і
дозволяє закріпити себе на панелі завдань так само, як будь-яка інша
встановлена програма.

## Обсяг цього циклу

**Робимо зараз:**
- Рефакторинг проєкту під FHS-структуру (фіксовані системні шляхи замість
  `SCRIPT_DIR`-відносних).
- Винесення захардкоджених параметрів камери (`RTSP_PORT`, `DEFAULT_IP`,
  `ONVIF_PORT`, `PROFILE_TOKEN`, `VELOCITY`, `STEP`) у користувацький
  конфіг-файл.
- Написання `PKGBUILD` (VCS-пакет, джерело — локальний git-репозиторій).
- Ініціалізація локального git-репозиторію прямо в поточній теці проєкту
  (`/home/m1ddler/Проекти/camera-viewer`), з першим комітом усіх файлів.
- Видалення `install.sh`/`Install.desktop` (повністю замінюються пакетом).
- Локальна перевірка збірки (`makepkg`, `namcap`, перегляд розкладки файлів
  пакету) і встановлення через `pacman -U` на цій машині.

**Явно поза обсягом цього циклу** (окремий, свідомий крок пізніше, коли
користувач буде готовий):
- Створення публічного git-хостингу (GitHub чи інший) і push коду туди.
- Реєстрація на aur.archlinux.org і подача заявки на сам AUR-пакет.
- Заміна `source=()` у PKGBUILD з локального шляху на публічний URL.

Ці кроки — видимі іншим людям дії (публікація коду, створення публічного
акаунта/пакету), тому виконуються користувachem окремо й свідомо, не в межах
цього автоматизованого цикл.

## Назва та ідентифікація пакету

- **Назва пакету:** `onvif-ptz-viewer-git` (суфікс `-git` — конвенція AUR для
  VCS-пакетів, що завжди збираються зі свіжого `HEAD`).
- Перевірено через AUR-пошук: пакета з такою назвою (і з назвою
  `camera-viewer`) не існує; є тематично близький `onvifviewer`, конфлікту
  назв немає.
- `provides=('onvif-ptz-viewer')`, `conflicts=('onvif-ptz-viewer')` — щоб у
  майбутньому можна було випустити не-`-git` версію під коротшою назвою без
  конфлікту.
- **Ліцензія:** MIT. Файл `LICENSE` (текст стандартної MIT-ліцензії, рік
  2026, автор — власник репозиторію) додається в корінь проєкту.

## Архітектура: розкладка файлів (FHS)

### Пакується (встановлюється `pacman`-ом, доступне лише для читання):

| Шлях | Походить від | Призначення |
|---|---|---|
| `/usr/bin/camera-viewer` | `camera-viewer.sh` | головний виконуваний файл, без розширення `.sh` (конвенція Arch) |
| `/usr/bin/camera-viewer-bind-keys` | `bind_keys.sh` | інтерактивна прив'язка клавіш; довша назва, щоб уникнути конфлікту з іншими пакетами через занадто загальне ім'я `bind-keys` |
| `/usr/lib/onvif-ptz-viewer/ptz_move.sh` | `ptz_move.sh` | внутрішній помічник, викликається з `mpv-input.conf`, користувач не запускає напряму |
| `/usr/lib/onvif-ptz-viewer/ptz_move.py` | `ptz_move.py` | внутрішній помічник |
| `/usr/lib/onvif-ptz-viewer/ws_discover_camera.py` | `ws_discover_camera.py` | внутрішній помічник |
| `/usr/lib/onvif-ptz-viewer/bind_keys.lua` | `config/bind_keys.lua` | внутрішній помічник для mpv |
| `/usr/share/applications/onvif-ptz-viewer.desktop` | новий файл (замінює генерацію в `install.sh`) | запис у меню програм; звідти користувач закріплює програму на панелі завдань |
| `/usr/share/licenses/onvif-ptz-viewer-git/LICENSE` | новий файл | текст ліцензії MIT |

### Не пакується (створюється користувацькими даними під час роботи, `pacman` це не чіпає):

| Шлях | Походить від | Призначення |
|---|---|---|
| `~/.config/onvif-ptz-viewer/config` | нові захардкоджені константи | `RTSP_PORT`, `DEFAULT_IP`, `ONVIF_PORT`, `PROFILE_TOKEN`, `VELOCITY`, `STEP` |
| `~/.config/onvif-ptz-viewer/ip.conf` | `config/ip.conf` | збережена IP камери |
| `~/.config/onvif-ptz-viewer/keybindings.conf` | `config/keybindings.conf` | прив'язки PTZ-клавіш |
| `~/.config/onvif-ptz-viewer/mpv-input.conf` | `config/mpv-input.conf` | генерується при кожному запуску `camera-viewer` |

### Видаляється повністю:

- `install.sh`
- `Install.desktop`
- Портативний режим ("скопіювати теку куди завгодно") — README більше не
  описує цей спосіб встановлення, єдиний офіційний шлях — через пакет.

## Потік даних (конфігурація)

Усі компоненти обчислюють `CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/onvif-ptz-viewer"`
незалежно (стандартний XDG Base Directory підхід), окрім Lua-скрипта, який
отримує цей шлях явно від bash-обгортки (щоб не дублювати XDG-логіку двома
мовами):

1. **`camera-viewer`**: обчислює `CONFIG_DIR`, робить `mkdir -p`, встановлює
   дефолти (`RTSP_PORT=554`, `DEFAULT_IP=192.168.10.3`), джерелить
   `$CONFIG_DIR/config` якщо є (перекриває дефолти). Шлях до `ptz_move.sh` —
   захардкоджена константа `PTZ_SCRIPT="/usr/lib/onvif-ptz-viewer/ptz_move.sh"`
   (більше не `$SCRIPT_DIR`-відносний). `generate_mpv_input_conf()` читає
   `$CONFIG_DIR/keybindings.conf`, пише `$CONFIG_DIR/mpv-input.conf`, як і
   раніше, лише з новим коренем шляху.

2. **`camera-viewer-bind-keys`**: обчислює той самий `CONFIG_DIR`, викликає
   `mpv --idle --force-window --script-opts=bindkeys-config_dir="$CONFIG_DIR"
   --script=/usr/lib/onvif-ptz-viewer/bind_keys.lua`.

3. **`bind_keys.lua`**: замість самостійного обчислення шляху до своєї
   директорії (як зараз) читає переданий шлях через
   `mp.get_opt("bindkeys-config_dir")`, використовує його як
   `KEYBINDINGS_FILE`. Решта логіки (стейт-машина, перелік клавіш-кандидатів,
   обробка конфліктів, skip через Enter/Esc) — без змін.

4. **`ptz_move.sh`**: обчислює `CONFIG_DIR`, встановлює дефолти
   (`ONVIF_PORT=8899`, `PROFILE_TOKEN=PROFILE_000`, `STEP=0.15`,
   `VELOCITY=0.7`), джерелить `$CONFIG_DIR/config` якщо є, читає
   `$CONFIG_DIR/ip.conf`, викликає:
   ```
   python3 /usr/lib/onvif-ptz-viewer/ptz_move.py "$ip" "$ONVIF_PORT" \
       "$PROFILE_TOKEN" "$1" "$STEP" "$VELOCITY"
   ```
   (додано новий 6-й аргумент `VELOCITY`, якого раніше не було).

5. **`ptz_move.py`**: константа `VELOCITY = 0.7` видаляється; замість неї —
   6-й позиційний аргумент командного рядка, опційний, з дефолтом `0.7` якщо
   не переданий (для зворотної сумісності при ручному виклику скрипта без
   6-го аргументу — не ламає `usage`).

## Формат `~/.config/onvif-ptz-viewer/config`

Плаский bash-sourceable файл (той самий стиль, що вже є в `keybindings.conf`,
але тут — прямий `source`, не парсинг по рядках, оскільки значення тут довільні
рядки/числа, а не обмежений набір напрямків):

```bash
RTSP_PORT=554
DEFAULT_IP=192.168.10.3
ONVIF_PORT=8899
PROFILE_TOKEN=PROFILE_000
VELOCITY=0.7
STEP=0.15
```

`camera-viewer` та `ptz_move.sh` роблять `[ -f "$CONFIG_DIR/config" ] && source
"$CONFIG_DIR/config"` **після** встановлення дефолтів — файл може містити лише
частину параметрів, решта лишається дефолтною. Файл не пишеться жодним
скриптом автоматично — користувач редагує (чи створює) його вручну під свою
камеру, за прикладом у README.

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

`url` у прикладі вище — плейсхолдер, який треба замінити реальним посиланням
щойно репозиторій опублікується (поза обсягом цього циклу); до того часу поле
не впливає на локальну збірку.

## `.desktop`-файл (новий файл `onvif-ptz-viewer.desktop`)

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

`Exec=camera-viewer` спрацює одразу після встановлення пакету, бо `/usr/bin`
завжди є в `PATH` — на відміну від поточного `install.sh`, який писав
абсолютний шлях до конкретної копії теки.

## Обробка помилок

| Ситуація | Поведінка |
|---|---|
| `~/.config/onvif-ptz-viewer/config` відсутній | Повна робота на дефолтах (як і зараз для `keybindings.conf`) |
| Бита лінія в `config` (синтаксично невалідний bash) | `source` поверне помилку в stderr для цієї лінії, але не перерве виконання скрипта (`set -u` не ловить синтаксичні помилки bash — це прийнятний ризик для файлу, який редагує сам користувач вручну, на відміну від машинно-генерованого `keybindings.conf`) |
| `~/.config/onvif-ptz-viewer/` не існує при першому запуску | `mkdir -p` створює її автоматично, як і зараз |
| Пакет видалено (`pacman -R`) | Файли користувача в `~/.config/onvif-ptz-viewer/` **не видаляються** (стандартна поведінка pacman для XDG-конфігів поза `/etc`) |

## Тестування

- **Існуючі bash-тести** (`tests/test_generate_mpv_input_conf.sh`) адаптуються:
  замість підміни `SCRIPT_DIR` тести підміняють `CONFIG_DIR` і нову
  захардкоджену константу `PTZ_SCRIPT` (виносимо її в змінну на початку файлу
  саме для цього, а не буквальний рядок всередині функції — щоб тести могли її
  перевизначити так само, як зараз `KEYBINDINGS_FILE`).
- **Синтаксична перевірка PKGBUILD:** `namcap PKGBUILD` (стандартний
  Arch-лінтер, ловить типові помилки: відсутні залежності, невірні права
  доступу, неправильні шляхи).
- **Реальна збірка:** `makepkg -si` в чистій теці збірки; перевірка розкладки
  файлів через `makepkg --packagelist` і вміст пакету через `pacman -Qlp
  onvif-ptz-viewer-git-*.pkg.tar.zst` — звірити зі списком шляхів вище.
- **Namcap на встановленому пакеті:** `namcap onvif-ptz-viewer-git-*.pkg.tar.zst`
  — ловить проблеми з правами файлів, залежностями, які `namcap PKGBUILD` міг
  пропустити.
- **Ручна E2E-перевірка (неминуча, як і Task 6 з попередньої фічі):**
  встановити пакет (`pacman -U`), перевірити появу "Камера" в меню програм,
  запустити, переконатись у роботі з реальною камерою, перевірити
  `camera-viewer-bind-keys`.

## Ризики й компроміси

- **Публікація на AUR — окремий крок, не частина цього циклу.** PKGBUILD із
  локальним `source=()` повністю робочий для `makepkg -si` вже зараз; заміна
  на публічний URL — це одна зміна рядка, коли користувач буде готовий.
- **`pkgver()` без тегів** генерує версії типу `r15.a1b2c3d` замість
  людяночитабельних `1.2.0` — стандартний, прийнятний компроміс для `-git`
  пакетів без формальних релізів; не проблема, бо не змінюємо цю практику
  пізніше без потреби.
- **Розширення `ptz_move.py`'s CLI (новий аргумент)** — мінімальна, необхідна
  зміна для переносу `VELOCITY` з константи в конфіг; дефолтне значення
  зберігає зворотну сумісність при ручному виклику з меншою кількістю
  аргументів.
