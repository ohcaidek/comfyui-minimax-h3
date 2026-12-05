#!/usr/bin/env bash
set -euo pipefail

export TMPDIR="${TMPDIR:-/workspace/tmp}"
export PYTORCH_CUDA_ALLOC_CONF="${PYTORCH_CUDA_ALLOC_CONF:-expandable_segments:True}"
export HF_HUB_ENABLE_HF_TRANSFER="${HF_HUB_ENABLE_HF_TRANSFER:-1}"

mkdir -p "$TMPDIR"

COMFY_DIR="/storage/ComfyUI"
VENV_PY="/opt/comfy-venv/bin/python"
PORT="${COMFYUI_PORT:-18188}"

# Auto-tune VRAM flags for RTX 4090 (24 GB) vs RTX 5090 (32 GB+) unless user explicitly sets COMFYUI_ARGS
if [ -n "${COMFYUI_ARGS:-}" ]; then
    ARGS="$COMFYUI_ARGS"
    PROFILE="custom (COMFYUI_ARGS env)"
else
    GPU_NAME="$(nvidia-smi --query-gpu=name --format=csv,noheader 2>/dev/null | head -n 1 | xargs || echo 'unknown')"
    GPU_VRAM_MIB="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | sort -n | head -n 1 | tr -dc '0-9' || true)"
    SYS_RAM_MIB="$(free -m 2>/dev/null | awk '/^Mem:/{print $2}' || echo 0)"

    if [ -n "$GPU_VRAM_MIB" ] && [ "$GPU_VRAM_MIB" -gt 26000 ]; then
        # RTX 5090 (32 GB VRAM) / 48 GB / 80 GB GPUs
        if [ "${SYS_RAM_MIB:-0}" -gt 0 ] && [ "${SYS_RAM_MIB:-0}" -le 70000 ]; then
            ARGS="--enable-cors-header --disable-cuda-malloc --disable-dynamic-vram --reserve-vram 2.0"
            PROFILE="RTX 5090 / >=32GB VRAM + <=64GB RAM (${GPU_NAME}, ${GPU_VRAM_MIB} MiB VRAM, ${SYS_RAM_MIB} MiB RAM)"
        else
            ARGS="--enable-cors-header --disable-cuda-malloc --disable-dynamic-vram"
            PROFILE="RTX 5090 / >=32GB VRAM (${GPU_NAME}, ${GPU_VRAM_MIB} MiB VRAM, ${SYS_RAM_MIB} MiB RAM)"
        fi
    else
        # RTX 4090 / RTX 3090 / <=24 GB VRAM: allow dynamic VRAM offload to system RAM + reserve 4.5 GB for MiniMax-H3 VAE int8_linear
        ARGS="--enable-cors-header --disable-cuda-malloc --reserve-vram 4.5"
        PROFILE="RTX 4090 / <=24GB VRAM (${GPU_NAME}, ${GPU_VRAM_MIB:-unknown} MiB VRAM, ${SYS_RAM_MIB} MiB RAM)"
    fi
fi

# Always ensure --enable-cors-header is present so Vast.ai Caddy proxy & Cloudflare Tunnel don't hit 403
case " $ARGS " in
    *" --enable-cors-header "*) ;;
    *) ARGS="--enable-cors-header $ARGS" ;;
esac

cd "$COMFY_DIR"
echo "[start-comfyui] GPU profile: $PROFILE"
echo "[start-comfyui] Launching ComfyUI on port $PORT with args: $ARGS"
# shellcheck disable=SC2086
exec "$VENV_PY" main.py --listen 0.0.0.0 --port "$PORT" $ARGS
