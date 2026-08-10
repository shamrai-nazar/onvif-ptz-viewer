#!/usr/bin/env python3
"""Іконка камери в системному треї: онлайн/офлайн-статус, меню швидкого запуску."""
import os
import re
import subprocess
import sys
from pathlib import Path

from PyQt6.QtCore import Qt, QTimer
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


BADGE_ICON_SIZES = (16, 22, 32, 48, 64, 128, 256)


def badge_icon(icon, color):
    # The system tray (StatusNotifierItem over D-Bus) requests a size Qt
    # picks at export time (commonly 128px), unrelated to the screen's
    # actual scale factor. A QIcon built from a single fixed-size pixmap
    # cannot be scaled up on demand, so a mismatched request gets padded
    # into a bigger, non-transparent canvas instead - a small icon on a
    # black square. Rendering at every standard size avoids that.
    result = QIcon()
    for size in BADGE_ICON_SIZES:
        pixmap = icon.pixmap(size, size)
        badged = QPixmap(size, size)
        badged.fill(Qt.GlobalColor.transparent)

        painter = QPainter(badged)
        painter.drawPixmap(0, 0, pixmap)

        badge_diameter = size * 0.42
        badge_rect_x = size - badge_diameter
        badge_rect_y = size - badge_diameter

        painter.setRenderHint(QPainter.RenderHint.Antialiasing)
        painter.setPen(QPen(QColor("white"), max(1, round(size / 32))))
        painter.setBrush(QBrush(QColor(color)))
        painter.drawEllipse(
            int(badge_rect_x), int(badge_rect_y), int(badge_diameter), int(badge_diameter)
        )
        painter.end()

        result.addPixmap(badged)

    return result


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

    config = read_config()
    state = {"lang": config["LANG_UI"], "online": None}

    base_icon = QIcon.fromTheme("camera-web")
    online_icon = badge_icon(base_icon, "green")
    offline_icon = badge_icon(base_icon, "red")

    tray = QSystemTrayIcon(online_icon)

    menu = QMenu()

    view_action = QAction()
    view_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer"]))
    menu.addAction(view_action)

    bind_action = QAction()
    bind_action.triggered.connect(lambda: subprocess.Popen(["camera-viewer-bind-keys"]))
    menu.addAction(bind_action)

    settings_action = QAction()
    menu.addAction(settings_action)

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
            merged = {**config, **new_values}
            try:
                write_config(merged)
            except OSError as err:
                strings = STRINGS[state["lang"]]
                QMessageBox.critical(
                    None, strings["error_save_title"], strings["error_save_body"].format(err=err)
                )
                return
            config.update(new_values)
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


if __name__ == "__main__":
    main()
