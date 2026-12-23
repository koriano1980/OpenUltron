"""Native macOS full-machine control layer for OpenUltron.

Provides 100% native macOS equivalents of OpenUltron's Windows desktop, Pilot,
OCR, app/window, and system control features, plus extended macOS capabilities:
- Quartz CGEvent mouse/keyboard/scroll/drag & Esc emergency stop
- NSWorkspace / AppleScript / AXUIElement app & window management
- System controls: volume, mute, brightness, Wi-Fi, Bluetooth, Dark Mode,
  Do Not Disturb, sleep/lock, battery/network/CPU/RAM telemetry
- Finder, files, clipboard (pbcopy/pbpaste), Safari/Chrome/Brave/Arc tabs,
  macOS Shortcuts (shortcuts run), and safety-gated shell commands
- Local screen capture (screencapture -x) & Apple Vision OCR
"""

from __future__ import annotations

import ctypes
import ctypes.util
import json
import logging
import math
import os
import re
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from typing import Any

import psutil

logger = logging.getLogger(__name__)

IS_MACOS = sys.platform == "darwin"

# macOS virtual keycodes (Carbon / HIToolbox Events.h)
_MAC_KEYCODES: dict[str, int] = {
    "a": 0x00, "s": 0x01, "d": 0x02, "f": 0x03, "h": 0x04, "g": 0x05, "z": 0x06,
    "x": 0x07, "c": 0x08, "v": 0x09, "b": 0x0B, "q": 0x0C, "w": 0x0D, "e": 0x0E,
    "r": 0x0F, "y": 0x10, "t": 0x11, "1": 0x12, "2": 0x13, "3": 0x14, "4": 0x15,
    "6": 0x16, "5": 0x17, "=": 0x18, "9": 0x19, "7": 0x1A, "-": 0x1B, "8": 0x1C,
    "0": 0x1D, "]": 0x1E, "o": 0x1F, "u": 0x20, "[": 0x21, "i": 0x22, "p": 0x23,
    "enter": 0x24, "return": 0x24, "l": 0x25, "j": 0x26, "'": 0x27, "k": 0x28,
    ";": 0x29, "\\": 0x2A, ",": 0x2B, "/": 0x2C, "n": 0x2D, "m": 0x2E, ".": 0x2F,
    "tab": 0x30, "space": 0x31, "`": 0x32, "backspace": 0x33, "delete": 0x75,
    "esc": 0x35, "escape": 0x35,
    "f1": 0x7A, "f2": 0x78, "f3": 0x63, "f4": 0x76, "f5": 0x60, "f6": 0x61,
    "f7": 0x62, "f8": 0x64, "f9": 0x65, "f10": 0x6D, "f11": 0x67, "f12": 0x6F,
    "home": 0x73, "pageup": 0x74, "end": 0x77, "pagedown": 0x79,
    "left": 0x7B, "right": 0x7C, "down": 0x7D, "up": 0x7E,
}

# CGEventFlags bitmasks
_FLAG_SHIFT = 0x00020000
_FLAG_CTRL = 0x00040000
_FLAG_ALT = 0x00080000
_FLAG_CMD = 0x00100000

_MODIFIER_FLAGS: dict[str, int] = {
    "shift": _FLAG_SHIFT,
    "ctrl": _FLAG_CTRL,
    "control": _FLAG_CTRL,
    "alt": _FLAG_ALT,
    "option": _FLAG_ALT,
    "opt": _FLAG_ALT,
    "cmd": _FLAG_CMD,
    "command": _FLAG_CMD,
    "super": _FLAG_CMD,
    "win": _FLAG_CMD,
    "meta": _FLAG_CMD,
}

_PROTECTED_APPS = {
    "finder",
    "dock",
    "windowserver",
    "loginwindow",
    "systemuiserver",
    "controlcenter",
    "openultronmac",
}

_RISKY_SHELL = re.compile(
    r"\b(rm\s+-rf|sudo|diskutil\s+erase|mkfs|dd\s+if=|shutdown|reboot|halt|killall\s+-9|launchctl\s+unload|defaults\s+delete)\b",
    re.I,
)


def _run_cmd(cmd: list[str], *, input_text: str | None = None, timeout: int = 15) -> subprocess.CompletedProcess[str]:
    return subprocess.run(
        cmd,
        input=input_text,
        capture_output=True,
        text=True,
        timeout=timeout,
        check=False,
    )


def _osascript(script: str, timeout: int = 12) -> tuple[bool, str]:
    if not IS_MACOS:
        return False, "osascript is only available on macOS"
    try:
        res = _run_cmd(["osascript", "-e", script], timeout=timeout)
        out = (res.stdout or res.stderr or "").strip()
        return res.returncode == 0, out
    except (OSError, subprocess.SubprocessError) as exc:
        return False, str(exc)


def _escape_applescript(text: str) -> str:
    return text.replace("\\", "\\\\").replace('"', '\\"')


# ---------------------------------------------------------------------------
# Quartz CGEvent input backend (PyObjC Quartz primary, ctypes fallback)
# ---------------------------------------------------------------------------

def _quartz():
    if not IS_MACOS:
        return None
    try:
        import Quartz  # type: ignore[import-not-found]

        return Quartz
    except ImportError:
        return None


class _CGPoint(ctypes.Structure):
    _fields_ = [("x", ctypes.c_double), ("y", ctypes.c_double)]


_APP_SERVICES: ctypes.CDLL | None = None


def _app_services() -> ctypes.CDLL | None:
    global _APP_SERVICES
    if not IS_MACOS:
        return None
    if _APP_SERVICES is None:
        lib_path = "/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices"
        try:
            lib = ctypes.CDLL(lib_path)
            lib.CGEventCreate.argtypes = [ctypes.c_void_p]
            lib.CGEventCreate.restype = ctypes.c_void_p
            lib.CGEventGetLocation.argtypes = [ctypes.c_void_p]
            lib.CGEventGetLocation.restype = _CGPoint
            lib.CFRelease.argtypes = [ctypes.c_void_p]
            lib.CFRelease.restype = None
            lib.CGEventCreateMouseEvent.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint32,
                _CGPoint,
                ctypes.c_uint32,
            ]
            lib.CGEventCreateMouseEvent.restype = ctypes.c_void_p
            lib.CGEventPost.argtypes = [ctypes.c_uint32, ctypes.c_void_p]
            lib.CGEventPost.restype = None
            lib.CGEventSetIntegerValueField.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint32,
                ctypes.c_int64,
            ]
            lib.CGEventSetIntegerValueField.restype = None
            lib.CGEventCreateKeyboardEvent.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint16,
                ctypes.c_bool,
            ]
            lib.CGEventCreateKeyboardEvent.restype = ctypes.c_void_p
            lib.CGEventSetFlags.argtypes = [ctypes.c_void_p, ctypes.c_uint64]
            lib.CGEventSetFlags.restype = None
            lib.CGEventKeyboardSetUnicodeString.argtypes = [
                ctypes.c_void_p,
                ctypes.c_size_t,
                ctypes.POINTER(ctypes.c_uint16),
            ]
            lib.CGEventKeyboardSetUnicodeString.restype = None
            lib.CGEventCreateScrollWheelEvent.argtypes = [
                ctypes.c_void_p,
                ctypes.c_uint32,
                ctypes.c_uint32,
                ctypes.c_int32,
                ctypes.c_int32,
            ]
            lib.CGEventCreateScrollWheelEvent.restype = ctypes.c_void_p
            lib.CGEventSourceKeyState.argtypes = [ctypes.c_uint32, ctypes.c_uint16]
            lib.CGEventSourceKeyState.restype = ctypes.c_bool
            _APP_SERVICES = lib
        except OSError:
            logger.debug("Unable to load ApplicationServices.framework", exc_info=True)
            return None
    return _APP_SERVICES


def cursor_pos() -> tuple[int, int]:
    """Return current screen cursor position (x, y) on macOS."""
    q = _quartz()
    if q is not None:
        ev = q.CGEventCreate(None)
        loc = q.CGEventGetLocation(ev)
        return int(loc.x), int(loc.y)
    lib = _app_services()
    if lib is not None:
        ev = lib.CGEventCreate(None)
        if ev:
            try:
                pt = lib.CGEventGetLocation(ev)
                return int(pt.x), int(pt.y)
            finally:
                lib.CFRelease(ev)
    return 0, 0


def is_escape_pressed() -> bool:
    """Check whether the Escape key (keycode 53) is currently pressed."""
    q = _quartz()
    if q is not None:
        return bool(q.CGEventSourceKeyState(q.kCGEventSourceStateHIDSystemState, 0x35))
    lib = _app_services()
    if lib is not None:
        return bool(lib.CGEventSourceKeyState(1, 0x35))
    return False


def move_mouse(x: int, y: int) -> None:
    """Move cursor to screen coordinates (x, y)."""
    q = _quartz()
    if q is not None:
        ev = q.CGEventCreateMouseEvent(None, q.kCGEventMouseMoved, (float(x), float(y)), 0)
        q.CGEventPost(q.kCGHIDEventTap, ev)
        return
    lib = _app_services()
    if lib is not None:
        ev = lib.CGEventCreateMouseEvent(None, 5, _CGPoint(float(x), float(y)), 0)
        if ev:
            try:
                lib.CGEventPost(0, ev)
            finally:
                lib.CFRelease(ev)


def click_at(x: int, y: int, *, double: bool = False, right: bool = False) -> None:
    """Move mouse to (x, y) and perform left/right single or double click."""
    move_mouse(x, y)
    time.sleep(0.04)
    q = _quartz()
    if q is not None:
        down_t = q.kCGEventRightMouseDown if right else q.kCGEventLeftMouseDown
        up_t = q.kCGEventRightMouseUp if right else q.kCGEventLeftMouseUp
        btn = q.kCGMouseButtonRight if right else q.kCGMouseButtonLeft
        for click_n in range(1, 3 if double else 2):
            ev_d = q.CGEventCreateMouseEvent(None, down_t, (float(x), float(y)), btn)
            ev_u = q.CGEventCreateMouseEvent(None, up_t, (float(x), float(y)), btn)
            q.CGEventSetIntegerValueField(ev_d, q.kCGMouseEventClickState, click_n)
            q.CGEventSetIntegerValueField(ev_u, q.kCGMouseEventClickState, click_n)
            q.CGEventPost(q.kCGHIDEventTap, ev_d)
            q.CGEventPost(q.kCGHIDEventTap, ev_u)
            time.sleep(0.04)
        return
    lib = _app_services()
    if lib is not None:
        # kCGEventLeftMouseDown=1, Up=2, RightDown=3, RightUp=4
        down_t, up_t, btn = (3, 4, 1) if right else (1, 2, 0)
        for click_n in range(1, 3 if double else 2):
            ev_d = lib.CGEventCreateMouseEvent(None, down_t, _CGPoint(float(x), float(y)), btn)
            ev_u = lib.CGEventCreateMouseEvent(None, up_t, _CGPoint(float(x), float(y)), btn)
            try:
                if ev_d:
                    lib.CGEventSetIntegerValueField(ev_d, 1, click_n)
                    lib.CGEventPost(0, ev_d)
                if ev_u:
                    lib.CGEventSetIntegerValueField(ev_u, 1, click_n)
                    lib.CGEventPost(0, ev_u)
            finally:
                if ev_d:
                    lib.CFRelease(ev_d)
                if ev_u:
                    lib.CFRelease(ev_u)
            time.sleep(0.04)


def scroll(x: int, y: int, direction: str, steps: int = 4) -> None:
    """Scroll mouse wheel at (x, y) in direction up/down/left/right."""
    move_mouse(x, y)
    time.sleep(0.04)
    dy = 3 if direction == "up" else (-3 if direction == "down" else 0)
    dx = 3 if direction == "left" else (-3 if direction == "right" else 0)
    q = _quartz()
    if q is not None:
        for _ in range(max(1, steps)):
            ev = q.CGEventCreateScrollWheelEvent(None, q.kCGScrollEventUnitLine, 2, dy, dx)
            q.CGEventPost(q.kCGHIDEventTap, ev)
            time.sleep(0.04)
        return
    lib = _app_services()
    if lib is not None:
        for _ in range(max(1, steps)):
            ev = lib.CGEventCreateScrollWheelEvent(None, 1, 2, dy, dx)
            if ev:
                try:
                    lib.CGEventPost(0, ev)
                finally:
                    lib.CFRelease(ev)
            time.sleep(0.04)


def drag(start: tuple[int, int], end: tuple[int, int]) -> None:
    """Left-drag from start (x, y) to end (x, y)."""
    x0, y0 = float(start[0]), float(start[1])
    x1, y1 = float(end[0]), float(end[1])
    move_mouse(int(x0), int(y0))
    time.sleep(0.06)
    q = _quartz()
    if q is not None:
        q.CGEventPost(q.kCGHIDEventTap, q.CGEventCreateMouseEvent(None, q.kCGEventLeftMouseDown, (x0, y0), q.kCGMouseButtonLeft))
        try:
            for i in range(1, 21):
                px = x0 + (x1 - x0) * i / 20.0
                py = y0 + (y1 - y0) * i / 20.0
                q.CGEventPost(q.kCGHIDEventTap, q.CGEventCreateMouseEvent(None, q.kCGEventLeftMouseDragged, (px, py), q.kCGMouseButtonLeft))
                time.sleep(0.015)
        finally:
            q.CGEventPost(q.kCGHIDEventTap, q.CGEventCreateMouseEvent(None, q.kCGEventLeftMouseUp, (x1, y1), q.kCGMouseButtonLeft))
        return
    lib = _app_services()
    if lib is not None:
        # LeftDown=1, LeftDragged=6, LeftUp=2
        ev_d = lib.CGEventCreateMouseEvent(None, 1, _CGPoint(x0, y0), 0)
        if ev_d:
            lib.CGEventPost(0, ev_d)
            lib.CFRelease(ev_d)
        try:
            for i in range(1, 21):
                px = x0 + (x1 - x0) * i / 20.0
                py = y0 + (y1 - y0) * i / 20.0
                ev_m = lib.CGEventCreateMouseEvent(None, 6, _CGPoint(px, py), 0)
                if ev_m:
                    lib.CGEventPost(0, ev_m)
                    lib.CFRelease(ev_m)
                time.sleep(0.015)
        finally:
            ev_u = lib.CGEventCreateMouseEvent(None, 2, _CGPoint(x1, y1), 0)
            if ev_u:
                lib.CGEventPost(0, ev_u)
                lib.CFRelease(ev_u)


def press_combo(combo: str) -> None:
    """Press a key or shortcut like 'cmd+c', 'cmd+space', 'ctrl+tab', 'enter'."""
    parts = [p.strip().lower() for p in combo.split("+") if p.strip()]
    flags = 0
    keycode: int | None = None
    for part in parts:
        if part in _MODIFIER_FLAGS:
            flags |= _MODIFIER_FLAGS[part]
        elif part in _MAC_KEYCODES:
            keycode = _MAC_KEYCODES[part]
        else:
            raise ValueError(f"Unknown macOS key: {part}")
    if keycode is None:
        raise ValueError(f"No primary key in combo: {combo}")
    q = _quartz()
    if q is not None:
        ev_d = q.CGEventCreateKeyboardEvent(None, keycode, True)
        ev_u = q.CGEventCreateKeyboardEvent(None, keycode, False)
        if flags:
            q.CGEventSetFlags(ev_d, flags)
            q.CGEventSetFlags(ev_u, flags)
        q.CGEventPost(q.kCGHIDEventTap, ev_d)
        q.CGEventPost(q.kCGHIDEventTap, ev_u)
        return
    lib = _app_services()
    if lib is not None:
        ev_d = lib.CGEventCreateKeyboardEvent(None, keycode, True)
        ev_u = lib.CGEventCreateKeyboardEvent(None, keycode, False)
        try:
            if ev_d:
                if flags:
                    lib.CGEventSetFlags(ev_d, flags)
                lib.CGEventPost(0, ev_d)
            if ev_u:
                if flags:
                    lib.CGEventSetFlags(ev_u, flags)
                lib.CGEventPost(0, ev_u)
        finally:
            if ev_d:
                lib.CFRelease(ev_d)
            if ev_u:
                lib.CFRelease(ev_u)


def type_text(text: str, newline: str = "enter") -> None:
    """Type Unicode text using Quartz CGEventKeyboardSetUnicodeString."""
    q = _quartz()
    lib = _app_services() if q is None else None
    for ch in text:
        if ch == "\n":
            press_combo(newline)
            time.sleep(0.01)
            continue
        if q is not None:
            ev_d = q.CGEventCreateKeyboardEvent(None, 0, True)
            ev_u = q.CGEventCreateKeyboardEvent(None, 0, False)
            q.CGEventKeyboardSetUnicodeString(ev_d, len(ch), ch)
            q.CGEventKeyboardSetUnicodeString(ev_u, len(ch), ch)
            q.CGEventPost(q.kCGHIDEventTap, ev_d)
            q.CGEventPost(q.kCGHIDEventTap, ev_u)
        elif lib is not None:
            utf16 = ch.encode("utf-16-le")
            units = (ctypes.c_uint16 * (len(utf16) // 2)).from_buffer_copy(utf16)
            ev_d = lib.CGEventCreateKeyboardEvent(None, 0, True)
            ev_u = lib.CGEventCreateKeyboardEvent(None, 0, False)
            try:
                if ev_d:
                    lib.CGEventKeyboardSetUnicodeString(ev_d, len(units), units)
                    lib.CGEventPost(0, ev_d)
                if ev_u:
                    lib.CGEventKeyboardSetUnicodeString(ev_u, len(units), units)
                    lib.CGEventPost(0, ev_u)
            finally:
                if ev_d:
                    lib.CFRelease(ev_d)
                if ev_u:
                    lib.CFRelease(ev_u)
        time.sleep(0.008)


# ---------------------------------------------------------------------------
# Apps, windows & Accessibility UI tree
# ---------------------------------------------------------------------------

def idle_seconds() -> float:
    """Seconds since last keyboard/mouse HID input on macOS."""
    if not IS_MACOS:
        return 0.0
    try:
        out = _run_cmd(["ioreg", "-c", "IOHIDSystem"], timeout=3).stdout
        m = re.search(r'"HIDIdleTime"\s*=\s*(\d+)', out)
        if m:
            return int(m.group(1)) / 1e9
    except (OSError, subprocess.SubprocessError, ValueError):
        pass
    return 0.0


def frontmost_app() -> str | None:
    """Return the localized name of the frontmost macOS application."""
    if not IS_MACOS:
        return None
    try:
        from AppKit import NSWorkspace  # type: ignore[import-not-found]

        app = NSWorkspace.sharedWorkspace().frontmostApplication()
        if app is not None:
            return str(app.localizedName() or "") or None
    except ImportError:
        pass
    ok, out = _osascript(
        'tell application "System Events" to get name of first application process whose frontmost is true'
    )
    return out if ok and out else None


def list_running_apps() -> list[dict[str, Any]]:
    """List regular GUI applications currently running on macOS."""
    if not IS_MACOS:
        return []
    try:
        from AppKit import NSApplicationActivationPolicyRegular, NSWorkspace  # type: ignore[import-not-found]

        out = []
        for app in NSWorkspace.sharedWorkspace().runningApplications():
            if app.activationPolicy() == NSApplicationActivationPolicyRegular:
                out.append(
                    {
                        "name": str(app.localizedName() or ""),
                        "bundle_id": str(app.bundleIdentifier() or ""),
                        "pid": int(app.processIdentifier()),
                        "active": bool(app.isActive()),
                    }
                )
        return out
    except ImportError:
        ok, raw = _osascript(
            'tell application "System Events" to get name of every application process whose background only is false'
        )
        if not ok or not raw:
            return []
        return [{"name": n.strip(), "bundle_id": "", "pid": 0, "active": False} for n in raw.split(",") if n.strip()]


def installed_apps() -> dict[str, Path]:
    """Scan standard macOS .app directories."""
    roots = [
        Path("/Applications"),
        Path("/System/Applications"),
        Path("/System/Applications/Utilities"),
        Path.home() / "Applications",
    ]
    found: dict[str, Path] = {}
    for root in roots:
        if not root.is_dir():
            continue
        for entry in root.iterdir():
            if entry.suffix == ".app":
                found.setdefault(entry.stem.lower(), entry)
    return found


def open_app(name: str) -> str:
    """Open or activate a macOS application by name."""
    if not IS_MACOS:
        return f"macOS open_app not supported on {sys.platform}"
    clean = name.strip()
    res = _run_cmd(["open", "-a", clean], timeout=10)
    if res.returncode == 0:
        return f"Opened {clean}."
    apps = installed_apps()
    key = clean.lower()
    match = apps.get(key) or next((p for k, p in apps.items() if key in k), None)
    if match:
        _run_cmd(["open", str(match)], timeout=10)
        return f"Opened {match.stem}."
    return f"Could not find macOS app '{clean}'."


def focus_app(name: str) -> bool:
    """Bring an application to the foreground."""
    safe = _escape_applescript(name.strip())
    ok, _ = _osascript(f'tell application "{safe}" to activate')
    return ok


def close_app(name: str, *, force: bool = False) -> str:
    """Quit a macOS app gracefully (or terminate if force=True)."""
    if name.strip().lower() in _PROTECTED_APPS:
        return f"{name} is a protected macOS system app and will not be closed."
    safe = _escape_applescript(name.strip())
    if not force:
        ok, _ = _osascript(f'tell application "{safe}" to quit')
        if ok:
            return f"Asked {name} to quit."
    killed = 0
    for proc in psutil.process_iter(["name"]):
        try:
            pname = (proc.info["name"] or "").lower()
            if name.strip().lower() in pname and pname not in _PROTECTED_APPS:
                proc.terminate()
                killed += 1
        except psutil.Error:
            pass
    return f"Closed {name} ({killed} process(es))." if killed else f"{name} does not appear to be running."


def get_screen_bounds() -> tuple[int, int, int, int]:
    """Return main display bounds (x, y, width, height)."""
    if not IS_MACOS:
        return (0, 0, 1920, 1080)
    q = _quartz()
    if q is not None:
        b = q.CGDisplayBounds(q.CGMainDisplayID())
        return (int(b.origin.x), int(b.origin.y), int(b.size.width), int(b.size.height))
    ok, out = _osascript('tell application "Finder" to get bounds of window of desktop')
    if ok and out:
        nums = [int(n.strip()) for n in out.split(",") if n.strip().lstrip("-").isdigit()]
        if len(nums) == 4:
            return (nums[0], nums[1], nums[2], nums[3])
    return (0, 0, 1440, 900)


def window_action(
    app: str,
    action: str,
    *,
    x: int | None = None,
    y: int | None = None,
    width: int | None = None,
    height: int | None = None,
) -> str:
    """Manage macOS windows: list, focus, minimize, maximize, left_half, right_half, center, move, resize."""
    target = app.strip() or (frontmost_app() or "Finder")
    safe = _escape_applescript(target)
    act = action.strip().lower()

    if act == "list":
        ok, out = _osascript(
            f'tell application "System Events" to tell process "{safe}" to get {{name, position, size}} of every window'
        )
        return out if ok and out else f"No visible windows found for {target}."

    if act == "focus":
        return f"Focused {target}." if focus_app(target) else f"Could not focus {target}."

    if act == "minimize":
        ok, err = _osascript(
            f'tell application "System Events" to tell process "{safe}" to set value of attribute "AXMinimized" of window 1 to true'
        )
        return f"Minimized {target}." if ok else f"Could not minimize {target}: {err}"

    sx, sy, sw, sh = get_screen_bounds()
    top_bar = 28
    usable_h = max(300, sh - top_bar)
    presets = {
        "maximize": (sx, sy + top_bar, sw, usable_h),
        "left_half": (sx, sy + top_bar, sw // 2, usable_h),
        "right_half": (sx + sw // 2, sy + top_bar, sw // 2, usable_h),
        "center": (sx + sw // 8, sy + top_bar + usable_h // 8, int(sw * 0.75), int(usable_h * 0.75)),
    }
    if act in presets:
        x, y, width, height = presets[act]

    if act == "fullscreen":
        ok, err = _osascript(
            f'tell application "System Events" to tell process "{safe}" to set value of attribute "AXFullScreen" of window 1 to true'
        )
        return f"Toggled fullscreen for {target}." if ok else f"Could not fullscreen {target}: {err}"

    parts: list[str] = []
    if x is not None and y is not None:
        parts.append(f"set position of window 1 to {{{int(x)}, {int(y)}}}")
    if width is not None and height is not None:
        parts.append(f"set size of window 1 to {{{int(width)}, {int(height)}}}")
    if not parts:
        return f"Unsupported window action '{action}'."
    body = "\n".join(parts)
    ok, err = _osascript(
        f'tell application "{safe}" to activate\n'
        f'tell application "System Events" to tell process "{safe}"\n{body}\nend tell'
    )
    return f"Updated window for {target} ({act})." if ok else f"Window action failed for {target}: {err}"


def list_ui_elements(app: str = "", limit: int = 80) -> list[dict[str, Any]]:
    """Read accessible UI elements of the target or frontmost app window."""
    target = app.strip() or (frontmost_app() or "")
    if not target or not IS_MACOS:
        return []
    safe = _escape_applescript(target)
    script = f"""
tell application "System Events"
  tell process "{safe}"
    if (count of windows) is 0 then return ""
    set outList to {{}}
    set elems to entire contents of window 1
    set maxN to {int(limit)}
    set i to 0
    repeat with e in elems
      set i to i + 1
      if i > maxN then exit repeat
      try
        set r to role of e
        set n to name of e
        if n is missing value then set n to description of e
        if n is missing value then set n to ""
        set p to position of e
        set s to size of e
        set end of outList to (r as text) & "\t" & (n as text) & "\t" & (item 1 of p as text) & "\t" & (item 2 of p as text) & "\t" & (item 1 of s as text) & "\t" & (item 2 of s as text)
      end try
    end repeat
    set AppleScript's text item delimiters to linefeed
    return outList as text
  end tell
end tell
"""
    ok, raw = _osascript(script, timeout=8)
    if not ok or not raw:
        return []
    items: list[dict[str, Any]] = []
    for line in raw.splitlines():
        cols = line.split("\t")
        if len(cols) != 6:
            continue
        role, name, px, py, sw, sh = cols
        try:
            x, y, w, h = int(float(px)), int(float(py)), int(float(sw)), int(float(sh))
        except ValueError:
            continue
        if w <= 0 or h <= 0:
            continue
        items.append(
            {
                "role": role,
                "name": name.strip(),
                "x": x + w // 2,
                "y": y + h // 2,
                "w": w,
                "h": h,
                "password": "secure" in role.lower() or "password" in name.lower(),
            }
        )
    return items


def switch_browser_tab(site: str) -> bool:
    """Switch to an already-open tab matching *site* in Safari, Chrome, Brave, Arc, or Edge."""
    if not IS_MACOS:
        return False
    needle = _escape_applescript(site.lower().removeprefix("www.").split(".")[0])
    if len(needle) < 3:
        return False
    safari_script = f"""
tell application "Safari"
  if running then
    repeat with w in windows
      set idx to 0
      repeat with t in tabs of w
        set idx to idx + 1
        if (URL of t contains "{needle}") or (name of t contains "{needle}") then
          set current tab of w to t
          set index of w to 1
          activate
          return "ok"
        end if
      end repeat
    end repeat
  end if
end tell
"""
    ok, out = _osascript(safari_script, timeout=5)
    if ok and out == "ok":
        return True
    for browser in ("Google Chrome", "Brave Browser", "Arc", "Microsoft Edge"):
        chrome_script = f"""
tell application "{browser}"
  if running then
    repeat with w in windows
      set idx to 0
      repeat with t in tabs of w
        set idx to idx + 1
        if (URL of t contains "{needle}") or (title of t contains "{needle}") then
          set active tab index of w to idx
          set index of w to 1
          activate
          return "ok"
        end if
      end repeat
    end repeat
  end if
end tell
"""
        ok, out = _osascript(chrome_script, timeout=5)
        if ok and out == "ok":
            return True
    return False


# ---------------------------------------------------------------------------
# Full macOS System Control
# ---------------------------------------------------------------------------

def set_volume(level: int) -> str:
    lvl = max(0, min(int(level), 100))
    ok, err = _osascript(f"set volume output volume {lvl}")
    return f"Volume set to {lvl}%." if ok else f"Could not set volume: {err}"


def set_mute(muted: bool | None = None) -> str:
    if muted is None:
        ok, err = _osascript("set volume output muted (not (output muted of (get volume settings)))")
        return "Toggled mute." if ok else f"Could not toggle mute: {err}"
    val = "true" if muted else "false"
    ok, err = _osascript(f"set volume output muted {val}")
    return ("Muted audio." if muted else "Unmuted audio.") if ok else f"Could not change mute: {err}"


def adjust_volume(delta: int) -> str:
    ok, out = _osascript("output volume of (get volume settings)")
    cur = int(out) if ok and out.isdigit() else 50
    return set_volume(cur + delta)


def set_brightness(level: int) -> str:
    lvl = max(0, min(int(level), 100))
    frac = round(lvl / 100.0, 2)
    if cli := shutil.which("brightness"):
        res = _run_cmd([cli, str(frac)], timeout=6)
        if res.returncode == 0:
            return f"Brightness set to {lvl}%."
    # Fallback: step brightness keys via System Events
    steps = max(1, min(16, round(lvl / 6.25)))
    script = (
        'tell application "System Events"\n'
        "repeat 16 times\nkey code 145\nend repeat\n"
        f"repeat {steps} times\nkey code 144\nend repeat\n"
        "end tell"
    )
    ok, err = _osascript(script, timeout=8)
    return f"Brightness set to about {lvl}%." if ok else f"Could not set brightness: {err}"


def wifi_control(enabled: bool) -> str:
    state = "on" if enabled else "off"
    # Detect Wi-Fi device (usually en0 on Apple Silicon Macs)
    dev = "en0"
    ports = _run_cmd(["networksetup", "-listallhardwareports"], timeout=5).stdout
    m = re.search(r"Hardware Port: Wi-Fi\s+Device: (en\d+)", ports)
    if m:
        dev = m.group(1)
    res = _run_cmd(["networksetup", "-setairportpower", dev, state], timeout=8)
    if res.returncode == 0:
        return f"Wi-Fi turned {state} ({dev})."
    return f"Could not turn Wi-Fi {state}: {(res.stderr or res.stdout).strip()}"


def bluetooth_control(enabled: bool) -> str:
    state = "1" if enabled else "0"
    if cli := shutil.which("blueutil"):
        res = _run_cmd([cli, "-p", state], timeout=6)
        if res.returncode == 0:
            return f"Bluetooth turned {'on' if enabled else 'off'}."
    return "Install blueutil (brew install blueutil) to toggle Bluetooth directly from CLI."


def dark_mode(enabled: bool | None = None) -> str:
    if enabled is None:
        ok, err = _osascript('tell application "System Events" to tell appearance preferences to set dark mode to not dark mode')
        return "Toggled Dark Mode." if ok else f"Could not toggle Dark Mode: {err}"
    val = "true" if enabled else "false"
    ok, err = _osascript(f'tell application "System Events" to tell appearance preferences to set dark mode to {val}')
    return f"Dark Mode {'enabled' if enabled else 'disabled'}." if ok else f"Could not set Dark Mode: {err}"


def do_not_disturb(enabled: bool) -> str:
    # Uses macOS Shortcuts if user has a Focus shortcut, otherwise opens Focus Control
    shortcut = "Turn On Do Not Disturb" if enabled else "Turn Off Do Not Disturb"
    if shutil.which("shortcuts"):
        res = _run_cmd(["shortcuts", "run", shortcut], timeout=8)
        if res.returncode == 0:
            return f"Do Not Disturb {'enabled' if enabled else 'disabled'}."
    ok, _ = _osascript(
        'tell application "System Events" to tell process "ControlCenter" to click menu bar item "Focus" of menu bar 1'
    )
    return (
        f"Opened Focus control to set Do Not Disturb {'on' if enabled else 'off'}."
        if ok
        else "Tip: create a macOS Shortcut named 'Turn On Do Not Disturb' / 'Turn Off Do Not Disturb' for one-tap Focus control."
    )


def lock_screen() -> str:
    res = _run_cmd(["pmset", "displaysleepnow"], timeout=5)
    if res.returncode == 0:
        return "Mac display locked/asleep."
    ok, _ = _osascript('tell application "System Events" to keystroke "q" using {control down, command down}')
    return "Mac screen locked." if ok else "Could not lock screen."


def read_clipboard() -> str:
    res = _run_cmd(["pbpaste"], timeout=4)
    return res.stdout if res.returncode == 0 else ""


def write_clipboard(text: str) -> str:
    res = _run_cmd(["pbcopy"], input_text=text, timeout=4)
    return "Copied text to clipboard." if res.returncode == 0 else "Could not write clipboard."


def run_shortcut(name: str, input_text: str = "") -> str:
    if not shutil.which("shortcuts"):
        return "macOS Shortcuts CLI is not available."
    res = _run_cmd(["shortcuts", "run", name.strip()], input_text=input_text or None, timeout=30)
    if res.returncode == 0:
        out = (res.stdout or "").strip()
        return f"Shortcut '{name}' completed." + (f" Output: {out[:400]}" if out else "")
    return f"Shortcut '{name}' failed: {(res.stderr or res.stdout).strip()[:300]}"


def list_shortcuts() -> list[str]:
    if not shutil.which("shortcuts"):
        return []
    res = _run_cmd(["shortcuts", "list"], timeout=8)
    return [line.strip() for line in res.stdout.splitlines() if line.strip()] if res.returncode == 0 else []


def capture_screen(*, window_only: bool = False, region: tuple[int, int, int, int] | None = None) -> Path | None:
    """Capture macOS screen locally via screencapture -x (silent, no sound)."""
    if not IS_MACOS:
        return None
    tmp = Path(tempfile.mkstemp(prefix="ultron_screen_", suffix=".png")[1])
    cmd = ["screencapture", "-x"]
    if region is not None:
        x, y, w, h = region
        cmd += ["-R", f"{int(x)},{int(y)},{int(w)},{int(h)}"]
    elif window_only:
        # Capture frontmost window bounds via AppleScript if possible
        front = frontmost_app()
        if front:
            safe = _escape_applescript(front)
            ok, out = _osascript(
                f'tell application "System Events" to tell process "{safe}" to get {{position, size}} of window 1'
            )
            nums = [int(n.strip()) for n in out.replace("{", "").replace("}", "").split(",") if n.strip().lstrip("-").isdigit()] if ok else []
            if len(nums) == 4 and nums[2] > 0 and nums[3] > 0:
                cmd += ["-R", f"{nums[0]},{nums[1]},{nums[2]},{nums[3]}"]
    cmd.append(str(tmp))
    res = _run_cmd(cmd, timeout=10)
    if res.returncode == 0 and tmp.exists() and tmp.stat().st_size > 0:
        return tmp
    tmp.unlink(missing_ok=True)
    return None


def vision_ocr(image_path: Path) -> list[list[list[Any]]] | None:
    """Run native macOS Vision OCR (VNRecognizeTextRequest) on an image."""
    if not IS_MACOS or not image_path.exists():
        return None
    # Fast path: PyObjC Vision framework
    try:
        import Quartz  # type: ignore[import-not-found]
        import Vision  # type: ignore[import-not-found]
        from Foundation import NSURL  # type: ignore[import-not-found]

        url = NSURL.fileURLWithPath_(str(image_path))
        src = Quartz.CGImageSourceCreateWithURL(url, None)
        cg_img = Quartz.CGImageSourceCreateImageAtIndex(src, 0, None)
        img_w = float(Quartz.CGImageGetWidth(cg_img))
        img_h = float(Quartz.CGImageGetHeight(cg_img))
        req = Vision.VNRecognizeTextRequest.alloc().init()
        req.setRecognitionLevel_(Vision.VNRequestTextRecognitionLevelAccurate)
        req.setRecognitionLanguages_(["es-ES", "en-US"])
        handler = Vision.VNImageRequestHandler.alloc().initWithCGImage_options_(cg_img, {})
        ok, _err = handler.performRequests_error_([req], None)
        if not ok:
            return None
        lines: list[list[list[Any]]] = []
        for obs in req.results() or []:
            cand = obs.topCandidates_(1)
            if not cand:
                continue
            text = str(cand[0].string())
            box = obs.boundingBox()
            bx = box.origin.x * img_w
            by = (1.0 - box.origin.y - box.size.height) * img_h
            bw = box.size.width * img_w
            bh = box.size.height * img_h
            words = text.split()
            if not words:
                continue
            step = bw / len(words)
            lines.append([[w, bx + idx * step, by, step, bh] for idx, w in enumerate(words)])
        return lines
    except ImportError:
        pass
    except Exception:
        logger.debug("PyObjC Vision OCR failed", exc_info=True)
    return None


def system_telemetry() -> dict[str, Any]:
    """Comprehensive macOS telemetry: CPU, RAM, disk, chip, battery, network."""
    mem = psutil.virtual_memory()
    disk = shutil.disk_usage("/")
    info: dict[str, Any] = {
        "platform": sys.platform,
        "cpu_pct": psutil.cpu_percent(0.1),
        "ram_used_gb": round(mem.used / 2**30, 1),
        "ram_total_gb": round(mem.total / 2**30, 1),
        "ram_used_pct": mem.percent,
        "disk_free_gb": round(disk.free / 2**30, 1),
        "disk_used_pct": round(disk.used / disk.total * 100),
    }
    if IS_MACOS:
        chip = _run_cmd(["sysctl", "-n", "machdep.cpu.brand_string"], timeout=3).stdout.strip()
        if chip:
            info["chip"] = chip
        batt = _run_cmd(["pmset", "-g", "batt"], timeout=3).stdout
        m = re.search(r"(\d+)%;\s*([^;]+);", batt)
        if m:
            info["battery_pct"] = int(m.group(1))
            info["battery_state"] = m.group(2).strip()
        info["frontmost_app"] = frontmost_app() or ""
    return info


def check_permissions() -> dict[str, Any]:
    """Check macOS TCC permissions and return System Settings deep links."""
    accessibility = False
    screen_recording = False
    if IS_MACOS:
        try:
            lib = ctypes.CDLL("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices")
            lib.AXIsProcessTrusted.restype = ctypes.c_bool
            accessibility = bool(lib.AXIsProcessTrusted())
        except OSError:
            pass
        try:
            cg = ctypes.CDLL("/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics")
            cg.CGPreflightScreenCaptureAccess.restype = ctypes.c_bool
            screen_recording = bool(cg.CGPreflightScreenCaptureAccess())
        except OSError:
            pass
    return {
        "platform": sys.platform,
        "accessibility": accessibility,
        "screen_recording": screen_recording,
        "settings_urls": {
            "accessibility": "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
            "screen_recording": "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture",
            "automation": "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation",
            "microphone": "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone",
            "full_disk_access": "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles",
        },
    }


# ---------------------------------------------------------------------------
# Brain Tool Definitions & Dispatcher (active on macOS)
# ---------------------------------------------------------------------------

TOOLS: list[dict[str, Any]] = [
    {
        "type": "function",
        "function": {
            "name": "mac_window",
            "description": "Manage macOS windows: list, focus, minimize, maximize, left_half, right_half, center, fullscreen, move or resize.",
            "parameters": {
                "type": "object",
                "properties": {
                    "app": {"type": "string", "description": "App name (empty = active app)"},
                    "action": {
                        "type": "string",
                        "enum": ["list", "focus", "minimize", "maximize", "left_half", "right_half", "center", "fullscreen", "move", "resize"],
                    },
                    "x": {"type": "integer"},
                    "y": {"type": "integer"},
                    "width": {"type": "integer"},
                    "height": {"type": "integer"},
                },
                "required": ["action"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "mac_system",
            "description": "Control macOS system settings: wifi, bluetooth, dark_mode, dnd (Do Not Disturb), volume, mute, brightness, lock, sleep, telemetry, permissions.",
            "parameters": {
                "type": "object",
                "properties": {
                    "setting": {
                        "type": "string",
                        "enum": ["wifi", "bluetooth", "dark_mode", "dnd", "volume", "mute", "brightness", "lock", "sleep", "telemetry", "permissions"],
                    },
                    "enabled": {"type": "boolean"},
                    "level": {"type": "integer", "description": "0-100 for volume or brightness"},
                },
                "required": ["setting"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "mac_clipboard_write",
            "description": "Write text to the macOS clipboard (pbcopy).",
            "parameters": {
                "type": "object",
                "properties": {"text": {"type": "string"}},
                "required": ["text"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "mac_shortcut",
            "description": "List or run a macOS Shortcut using the native Shortcuts CLI.",
            "parameters": {
                "type": "object",
                "properties": {
                    "action": {"type": "string", "enum": ["list", "run"]},
                    "name": {"type": "string"},
                    "input_text": {"type": "string"},
                },
                "required": ["action"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "mac_finder",
            "description": "Reveal or open a file or folder in macOS Finder.",
            "parameters": {
                "type": "object",
                "properties": {
                    "path": {"type": "string"},
                    "reveal": {"type": "boolean", "description": "True to highlight in Finder, False to open"},
                },
                "required": ["path"],
            },
        },
    },
    {
        "type": "function",
        "function": {
            "name": "mac_run_command",
            "description": "Run a macOS shell command (always asks user confirmation before executing).",
            "parameters": {
                "type": "object",
                "properties": {"command": {"type": "string"}},
                "required": ["command"],
            },
        },
    },
]


def run(name: str, args: dict[str, Any], said: str) -> Any:
    if name == "mac_window":
        return window_action(
            str(args.get("app") or ""),
            str(args.get("action") or "list"),
            x=args.get("x"),
            y=args.get("y"),
            width=args.get("width"),
            height=args.get("height"),
        )

    if name == "mac_system":
        setting = str(args.get("setting") or "").lower()
        if setting == "telemetry":
            return system_telemetry()
        if setting == "permissions":
            return check_permissions()
        if setting == "volume":
            return set_volume(int(args.get("level") or 50))
        if setting == "mute":
            return set_mute(args.get("enabled"))
        if setting == "brightness":
            return set_brightness(int(args.get("level") or 70))
        if setting == "dark_mode":
            return dark_mode(args.get("enabled"))
        if setting == "dnd":
            return do_not_disturb(bool(args.get("enabled", True)))
        if setting == "lock":
            return lock_screen()
        if setting == "wifi":
            en = bool(args.get("enabled", True))
            if not en:
                return {
                    "confirm": "Voy a apagar el Wi-Fi de tu Mac. Di sí para confirmar o cancelar.",
                    "action": "wifi",
                    "args": {"enabled": False},
                }
            return wifi_control(True)
        if setting == "bluetooth":
            en = bool(args.get("enabled", True))
            if not en:
                return {
                    "confirm": "Voy a apagar el Bluetooth de tu Mac. Di sí para confirmar o cancelar.",
                    "action": "bluetooth",
                    "args": {"enabled": False},
                }
            return bluetooth_control(True)
        if setting == "sleep":
            return {
                "confirm": "Voy a poner tu Mac en reposo. Di sí para confirmar o cancelar.",
                "action": "sleep",
                "args": {},
            }
        return f"Unknown macOS setting: {setting}"

    if name == "mac_clipboard_write":
        return write_clipboard(str(args.get("text") or ""))

    if name == "mac_shortcut":
        act = str(args.get("action") or "list").lower()
        if act == "list":
            return {"shortcuts": list_shortcuts()}
        sname = str(args.get("name") or "").strip()
        if not sname:
            return "Specify the Shortcut name to run."
        return run_shortcut(sname, str(args.get("input_text") or ""))

    if name == "mac_finder":
        raw = str(args.get("path") or "").strip()
        p = Path(raw).expanduser()
        if not p.exists():
            return f"Path not found: {p}"
        cmd = ["open", "-R", str(p)] if args.get("reveal", True) else ["open", str(p)]
        res = _run_cmd(cmd, timeout=8)
        return f"Opened {p.name} in Finder." if res.returncode == 0 else f"Could not open {p}."

    if name == "mac_run_command":
        cmd = str(args.get("command") or "").strip()
        if not cmd:
            return "No command provided."
        risk_note = " (contiene operación de alto riesgo)" if _RISKY_SHELL.search(cmd) else ""
        return {
            "confirm": f"Voy a ejecutar en tu Mac{risk_note}: `{cmd[:140]}`. Di sí para ejecutar o cancelar.",
            "action": "shell",
            "args": {"command": cmd},
        }

    return f"Unknown macOS tool: {name}"


def execute(action: str, args: dict[str, Any]) -> str:
    """Execute a user-approved macOS action prepared by run()."""
    if action == "wifi":
        return wifi_control(bool(args.get("enabled", True)))
    if action == "bluetooth":
        return bluetooth_control(bool(args.get("enabled", True)))
    if action == "sleep":
        res = _run_cmd(["pmset", "sleepnow"], timeout=5)
        return "Mac going to sleep." if res.returncode == 0 else "Could not sleep Mac."
    if action == "shell":
        cmd = str(args.get("command") or "")
        res = _run_cmd(["/bin/zsh", "-lc", cmd], timeout=30)
        out = ((res.stdout or "") + ("\n" + res.stderr if res.stderr else "")).strip()
        return f"Exit {res.returncode}: {out[:1200]}" if out else f"Command exited with code {res.returncode}."
    return f"Unknown macOS action: {action}"
