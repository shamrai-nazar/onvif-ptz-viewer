#!/usr/bin/env python3
"""Тести для read_config/write_config/is_valid_ipv4 у camera-viewer-tray.py."""
import importlib.util
import shutil
import sys
import tempfile
from pathlib import Path

PROJECT_DIR = Path(__file__).resolve().parent.parent

spec = importlib.util.spec_from_file_location(
    "camera_viewer_tray", PROJECT_DIR / "camera-viewer-tray.py"
)
tray = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tray)

FAILURES = 0


def assert_eq(expected, actual, msg):
    global FAILURES
    if expected != actual:
        print(f"FAIL: {msg} (очікував: {expected!r}, отримав: {actual!r})")
        FAILURES += 1
    else:
        print(f"PASS: {msg}")


def with_tmp_config(func):
    tmpdir = tempfile.mkdtemp()
    tray.CONFIG_DIR = Path(tmpdir)
    tray.CONFIG_FILE = Path(tmpdir) / "config"
    try:
        func()
    finally:
        shutil.rmtree(tmpdir)


def test_read_config_defaults_when_missing():
    def run():
        values = tray.read_config()
        assert_eq(tray.DEFAULTS, values, "дефолти, коли config відсутній")
    with_tmp_config(run)


def test_read_config_overrides_known_keys():
    def run():
        tray.CONFIG_FILE.write_text("LANG_UI=en\nDEFAULT_IP=10.0.0.5\n")
        values = tray.read_config()
        assert_eq("en", values["LANG_UI"], "LANG_UI зчитується з config")
        assert_eq("10.0.0.5", values["DEFAULT_IP"], "DEFAULT_IP зчитується з config")
        assert_eq("554", values["RTSP_PORT"], "RTSP_PORT лишається дефолтним")
    with_tmp_config(run)


def test_read_config_falls_back_on_invalid_lang():
    def run():
        tray.CONFIG_FILE.write_text("LANG_UI=fr\n")
        values = tray.read_config()
        assert_eq("uk", values["LANG_UI"], "невідома LANG_UI повертається до uk")
    with_tmp_config(run)


def test_write_config_preserves_unknown_lines():
    def run():
        tray.CONFIG_FILE.write_text(
            "# коментар\nPROFILE_TOKEN=PROFILE_000\nRTSP_PORT=554\n"
        )
        values = dict(tray.DEFAULTS)
        values["RTSP_PORT"] = "8554"
        values["LANG_UI"] = "en"
        tray.write_config(values)

        content = tray.CONFIG_FILE.read_text()
        assert_eq(True, "# коментар" in content, "коментар збережено")
        assert_eq(True, "PROFILE_TOKEN=PROFILE_000" in content, "PROFILE_TOKEN збережено")
        assert_eq(True, "RTSP_PORT=8554" in content, "RTSP_PORT оновлено")
        assert_eq(True, "LANG_UI=en" in content, "LANG_UI додано, якого не було")
    with_tmp_config(run)


def test_write_config_deduplicates_repeated_managed_key():
    def run():
        tray.CONFIG_FILE.write_text("RTSP_PORT=554\nRTSP_PORT=999\n")
        values = dict(tray.DEFAULTS)
        values["RTSP_PORT"] = "8554"
        tray.write_config(values)

        content = tray.CONFIG_FILE.read_text()
        assert_eq(1, content.count("RTSP_PORT=8554"), "лише один рядок RTSP_PORT після дедуплікації")
        assert_eq(0, content.count("RTSP_PORT=999"), "застарілий дублікат видалено")
    with_tmp_config(run)


def test_is_valid_ipv4():
    assert_eq(True, tray.is_valid_ipv4("192.168.10.3"), "коректна IPv4")
    assert_eq(False, tray.is_valid_ipv4("192.168.10"), "замало октетів")
    assert_eq(False, tray.is_valid_ipv4("192.168.10.999"), "октет за межами 0-255")
    assert_eq(False, tray.is_valid_ipv4("не IP"), "довільний текст")
    assert_eq(False, tray.is_valid_ipv4("192.168.010.3"), "октет з ведучим нулем")
    assert_eq(True, tray.is_valid_ipv4("0.0.0.0"), "нульова адреса (без ведучих нулів)")


test_read_config_defaults_when_missing()
test_read_config_overrides_known_keys()
test_read_config_falls_back_on_invalid_lang()
test_write_config_preserves_unknown_lines()
test_write_config_deduplicates_repeated_managed_key()
test_is_valid_ipv4()

if FAILURES:
    print(f"{FAILURES} тест(ів) провалено")
    sys.exit(1)
print("Усі тести пройдено")
