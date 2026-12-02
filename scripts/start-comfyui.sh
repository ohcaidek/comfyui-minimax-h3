#!/usr/bin/env bash
set -euo pipefail

export TMPDIR="${TMPDIR:-/workspace/tmp}"
export PYTORCH_CUDA_ALLOC_CONF="${PYTORCH_CUDA_ALLOC_CONF:-expandable_segments:True}"
export HF_HUB_ENABLE_HF_TRANSFER="${HF_HUB_ENABLE_HF_TRANSFER:-1}"

mkdir -p "$TMPDIR"

COMFY_DIR="/storage/ComfyUI"
VENV_PY="/opt/comfy-venv/bin/python"
PORT="${COMFYUI_PORT:-18188}"
ARGS="${COMFYUI_ARGS:---enable-cors-header --disable-cuda-malloc --disable-dynamic-vram --reserve-vram 4.0}"

# Always ensure --enable-cors-header is present so Vast.ai Caddy proxy & Cloudflare Tunnel don't hit 403
case " $ARGS " in
    *" --enable-cors-header "*) ;;
    *) ARGS="--enable-cors-header $ARGS" ;;
esac

cd "$COMFY_DIR"
echo "[start-comfyui] Launching ComfyUI on port $PORT with args: $ARGS"
# shellcheck disable=SC2086
exec "$VENV_PY" main.py --listen 0.0.0.0 --port "$PORT" $ARGS
