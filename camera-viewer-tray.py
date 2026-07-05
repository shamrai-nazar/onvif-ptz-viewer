#!/usr/bin/env python3
"""Іконка камери в системному треї: онлайн/офлайн-статус, меню швидкого запуску."""
import os
import re
import subprocess
import sys
from pathlib import Path

from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QAction, QBrush, QColor, QIcon, QPainter, QPen, QPixmap
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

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

IP_RE = re.compile(r"\A(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\.(0|[1-9]\d{0,2})\Z")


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
                if key in written:
                    continue
                result.append(f"{key}={values[key]}")
                written.add(key)
                continue
        result.append(line)
    for key in MANAGED_KEYS:
        if key not in written:
            result.append(f"{key}={values[key]}")
    CONFIG_FILE.write_text("\n".join(result) + "\n")


def badge_icon(icon, color):
    size = 64
    pixmap = icon.pixmap(size, size)
    badged = QPixmap(pixmap.size())
    badged.fill(0)

    painter = QPainter(badged)
    painter.drawPixmap(0, 0, pixmap)

    badge_diameter = size * 0.42
    badge_rect_x = size - badge_diameter
    badge_rect_y = size - badge_diameter

    painter.setRenderHint(QPainter.RenderHint.Antialiasing)
    painter.setPen(QPen(QColor("white"), 2))
    painter.setBrush(QBrush(QColor(color)))
    painter.drawEllipse(
        int(badge_rect_x), int(badge_rect_y), int(badge_diameter), int(badge_diameter)
    )
    painter.end()

    return QIcon(badged)


def check_status():
    try:
        result = subprocess.run(
            [CHECK_STATUS_SCRIPT], capture_output=True, text=True, timeout=5
        )
        return result.stdout.strip() == "online"
    except Exception:
        return False


def main():
    app = QApplication(sys.argv)
    app.setQuitOnLastWindowClosed(False)

    base_icon = QIcon.fromTheme("camera-web")
    online_icon = badge_icon(base_icon, "green")
    offline_icon = badge_icon(base_icon, "red")

    tray = QSystemTrayIcon(online_icon)
    tray.setToolTip("Камера: перевірка...")

    menu = QMenu()

    view_action = QAction("Камера")
    view_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer"]))
    menu.addAction(view_action)

    bind_action = QAction("Прив'язати клавіші")
    bind_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer-bind-keys"]))
    menu.addAction(bind_action)

    menu.addSeparator()
    quit_action = QAction("Вийти")
    quit_action.triggered.connect(app.quit)
    menu.addAction(quit_action)

    tray.setContextMenu(menu)

    def on_activated(reason):
        if reason == QSystemTrayIcon.ActivationReason.Trigger:
            subprocess.Popen(["camera-viewer"])

    tray.activated.connect(on_activated)
    tray.show()

    def update_status():
        online = check_status()
        tray.setIcon(online_icon if online else offline_icon)
        tray.setToolTip("Камера: онлайн" if online else "Камера: офлайн")

    timer = QTimer()
    timer.timeout.connect(update_status)
    timer.start(POLL_INTERVAL_MS)
    update_status()

    sys.exit(app.exec())


if __name__ == "__main__":
    main()
