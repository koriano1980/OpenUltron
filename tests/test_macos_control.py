"""Unit tests for OpenUltron macOS native port (safe to run on Linux or macOS)."""

from __future__ import annotations

import sys

from ultron.server import desktop_control, macos_control, pc_control
from ultron import ultron_voice


def test_macos_control_tools_registered():
    names = {t["function"]["name"] for t in macos_control.TOOLS}
    assert {
        "mac_window",
        "mac_system",
        "mac_clipboard_write",
        "mac_shortcut",
        "mac_finder",
        "mac_run_command",
    }.issubset(names)


def test_macos_safety_confirmations():
    wifi_off = macos_control.run("mac_system", {"setting": "wifi", "enabled": False}, "turn off wifi")
    assert isinstance(wifi_off, dict) and "confirm" in wifi_off and wifi_off["action"] == "wifi"

    sleep_res = macos_control.run("mac_system", {"setting": "sleep"}, "sleep my mac")
    assert isinstance(sleep_res, dict) and "confirm" in sleep_res and sleep_res["action"] == "sleep"

    shell_res = macos_control.run("mac_run_command", {"command": "ls -la"}, "run ls")
    assert isinstance(shell_res, dict) and "confirm" in shell_res and shell_res["action"] == "shell"


def test_macos_permissions_and_telemetry():
    perms = macos_control.check_permissions()
    assert "settings_urls" in perms
    for key in ("accessibility", "screen_recording", "automation", "microphone", "full_disk_access"):
        assert key in perms["settings_urls"]
        assert perms["settings_urls"][key].startswith("x-apple.systempreferences:")

    tel = macos_control.system_telemetry()
    assert "cpu_pct" in tel and "ram_used_gb" in tel and "disk_free_gb" in tel


def test_cross_platform_imports_safe():
    # desktop_control must import cleanly on non-Windows without crashing on ctypes.windll
    if sys.platform != "win32":
        assert desktop_control._user32 is None
    status = pc_control.run("system_status", {}, "")
    assert "cpu_pct" in status and "ram_used_pct" in status


def test_spanish_voice_detection():
    assert ultron_voice.is_spanish("Hola, abre Safari y pon el volumen al 50 por ciento")
    assert ultron_voice.is_spanish("¿Qué hay en mi pantalla ahora?")
    assert not ultron_voice.is_spanish("Open Safari and set volume to 50 percent")
