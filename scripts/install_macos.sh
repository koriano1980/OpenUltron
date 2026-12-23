#!/usr/bin/env bash
set -euo pipefail

# OpenUltron — Instalador Nativo para macOS Apple Silicon (M1/M2/M3/M4)
ROOT_DIR="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Instalando OpenUltron Nativo para macOS (Apple Silicon arm64)..."

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: este script está diseñado para macOS."
  exit 1
fi

if ! command -v brew >/dev/null 2>&1; then
  echo "Aviso: Homebrew no está instalado. Instálalo desde https://brew.sh para utilidades opcionales (blueutil, brightness)."
fi

if ! command -v uv >/dev/null 2>&1; then
  echo "==> Instalando uv..."
  curl -LsSf https://astral.sh/uv/install.sh | sh
  export PATH="$HOME/.local/bin:$PATH"
fi

echo "==> Creando entorno virtual Python 3.12 con extras [macos]..."
uv venv --python 3.12 .venv
# shellcheck disable=SC1091
source .venv/bin/activate
uv pip install -e ".[macos]"

if command -v brew >/dev/null 2>&1; then
  echo "==> Instalando utilidades opcionales de control macOS (blueutil)..."
  brew list blueutil >/dev/null 2>&1 || brew install blueutil || true
fi

if command -v ollama >/dev/null 2>&1; then
  echo "==> Ollama detectado. Modelos locales listos:"
  ollama list || true
else
  echo "Aviso: Ollama no está instalado. Instálalo gratis desde https://ollama.com/download/mac para modelos 100% locales."
fi

echo ""
echo "✅ Backend de OpenUltron macOS listo."
echo "   Para iniciar el servidor manualmente:"
echo "     $ROOT_DIR/.venv/bin/python -m uvicorn ultron.server.app:app --host 127.0.0.1 --port 8000"
echo "   Para compilar la app nativa macOS y generar OpenUltron-Mac.dmg:"
echo "     bash $ROOT_DIR/macos-app/build_dmg.sh"
