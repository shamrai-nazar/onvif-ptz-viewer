#!/usr/bin/env python3
"""Іконка камери в системному треї: онлайн/офлайн-статус, меню швидкого запуску."""
import subprocess
import sys

from PyQt6.QtCore import QTimer
from PyQt6.QtGui import QAction, QBrush, QColor, QIcon, QPainter, QPen, QPixmap
from PyQt6.QtWidgets import QApplication, QMenu, QSystemTrayIcon

CHECK_STATUS_SCRIPT = "/usr/lib/onvif-ptz-viewer/check-status.sh"
POLL_INTERVAL_MS = 30_000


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
