# OpenUltron — Port Nativo Completo para macOS (Apple Silicon M4)

Este documento mapea cada módulo dependiente de Windows en `OpenUltron` a su implementación nativa equivalente en **macOS** (Apple Silicon `arm64`, macOS 14/15+), manteniendo compatibilidad total con Windows cuando corresponda (`sys.platform == "darwin"` vs `"win32"`).

## Mapa de Migración: Windows → macOS

| Área | Implementación Original (Windows) | Implementación Nativa macOS (`macos-native`) | Archivos |
| :--- | :--- | :--- | :--- |
| **Entrada Mouse y Teclado (Pilot)** | `ctypes.windll.user32` (`SetCursorPos`, `mouse_event`, `keybd_event`, `SendInput`) | Quartz `CGEvent` (vía `pyobjc-framework-Quartz` con respaldo puro `ctypes` a `ApplicationServices.framework`) | `src/ultron/server/macos_control.py`, `src/ultron/server/desktop_control.py` |
| **Parada de Emergencia Pilot** | `user32.GetAsyncKeyState(0x1B)` + `GetCursorPos` | `CGEventSourceKeyState(kCGEventSourceStateHIDSystemState, 53)` + `CGEventGetLocation` | `src/ultron/server/pilot_mode.py` |
| **Árbol UI y Ventanas** | `uiautomation` + `EnumWindows` + `SetForegroundWindow` | `NSWorkspace` + `AXUIElement` (Accessibility API) + AppleScript (`System Events`) | `src/ultron/server/macos_control.py`, `src/ultron/server/desktop_control.py` |
| **Gestión de Apps y Arranque** | `Start Menu`, `winreg` (`HKCU\...\Run`), `C:\` | `/Applications`, `~/Applications`, `open -a`, `~/Library/LaunchAgents`, `/` | `src/ultron/server/pc_control.py`, `src/ultron/ultron_desktop.py` |
| **Control Total del Sistema** | PowerShell WMI (brillo), `VK_VOLUME_*`, `LockWorkStation`, `rundll32` | Volumen/silencio (`osascript`), brillo, Wi-Fi (`networksetup`), Bluetooth (`blueutil`/IOBluetooth), Modo Oscuro, No Molestar, Atajos (`shortcuts run`), Finder, Portapapeles (`pbcopy`/`pbpaste`), pestañas Safari/Chrome/Brave/Arc, suspender/bloquear (`pmset`/`CGSession`) | `src/ultron/server/macos_control.py`, `src/ultron/server/assistant_tools.py` |
| **Lectura de Pantalla y OCR** | `PIL.ImageGrab` + `ocr.ps1` (WinRT OCR) | `screencapture -x` (pantalla completa o ventana activa) + Apple Vision (`VNRecognizeTextRequest`) | `src/ultron/server/macos_control.py`, `src/ultron/server/screen_text.py`, `src/ultron/server/assistant_tools.py` |
| **Seguimiento de Apps Activas** | `GetLastInputInfo` + `GetForegroundWindow` | `NSWorkspace.frontmostApplication` / AppleScript + `ioreg` `HIDIdleTime` | `src/ultron/server/app_tracker.py` |
| **Voz (Wake Word, STT y TTS)** | `openWakeWord` + `faster-whisper` + `edge-tts` + Windows SAPI | `openWakeWord` + `faster-whisper` + `edge-tts` (español/inglés) + respaldo offline nativo macOS `say` / `AVSpeechSynthesizer` | `src/ultron/ultron_voice.py`, `src/ultron/ultron_desktop.py` |
| **Esfera Flotante y App Desktop** | Tkinter / Win32 HWND + bandeja Windows | App nativa **SwiftUI** (`OpenUltronMac.app`) con esfera flotante `NSPanel` siempre encima, `MenuBarExtra`, medidores de aguja en vivo, chat voz/texto, confirmaciones de Pilot y asistente visual de permisos macOS | `macos-app/OpenUltronMac/` |
| **Instalación y Empaquetado** | `Start Ultron.cmd`, `deploy/windows/install.ps1` | Extra `[macos]` en `pyproject.toml`, `scripts/install_macos.sh`, `macos-app/build_dmg.sh` → `OpenUltron-Mac.dmg` | `pyproject.toml`, `scripts/install_macos.sh`, `macos-app/build_dmg.sh` |

## Permisos de macOS Necesarios para Control Total
1. **Accesibilidad** (`Privacy_Accessibility`): mouse, teclado, control de ventanas y modo Pilot.
2. **Grabación de Pantalla** (`Privacy_ScreenCapture`): lectura de pantalla local y Vision OCR.
3. **Automatización (Apple Events)** (`Privacy_Automation`): control de Finder, Safari, Chrome, System Events y apps.
4. **Micrófono** (`Privacy_Microphone`): activación por voz «Ultron» y dictado local.
5. **Acceso Total al Disco** (*opcional*, `Privacy_AllFiles`): solo si deseas que Ultron gestione archivos en carpetas protegidas.

Todos estos permisos se abren con un clic desde el asistente integrado en `OpenUltronMac.app`.
