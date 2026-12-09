#!/usr/bin/env bash
set -uo pipefail

if [ "${AUTO_DOWNLOAD_MODELS:-true}" = "false" ] || [ "${AUTO_DOWNLOAD_MODELS:-true}" = "0" ]; then
    echo "[download-models] AUTO_DOWNLOAD_MODELS is disabled. Skipping."
    exit 0
fi

MODELS="/workspace/ComfyUI/models"
GDOWN="/opt/comfy-venv/bin/gdown"

# Ensure all folders exist (with dedicated MiniMaxH3 subfolders)
mkdir -p \
    "$MODELS/grounding-dino" \
    "$MODELS/sam2" \
    "$MODELS/clip_vision" \
    "$MODELS/upscale_models" \
    "$MODELS/checkpoints" \
    "$MODELS/diffusion_models/MiniMaxH3" \
    "$MODELS/text_encoders/MiniMaxH3" \
    "$MODELS/vae/MiniMaxH3" \
    "$MODELS/vae_approx" \
    "$MODELS/latent_upscale_models/MiniMaxH3" \
    "$MODELS/loras/MiniMaxH3" \
    "$MODELS/LLM/GGUF"

dl_aria2() {
    local dir="$1"
    local filename="$2"
    local url="$3"
    local dest="$dir/$filename"

    if [ -s "$dest" ] && [ ! -f "${dest}.aria2" ]; then
        echo "[SKIP] Already exists: $dest"
        return 0
    fi

    echo "[DOWNLOAD] $filename -> $dir"
    local extra_args=()
    if [ -n "${HF_TOKEN:-}" ] && [[ "$url" == *"huggingface.co"* ]]; then
        extra_args+=(--header="Authorization: Bearer ${HF_TOKEN}")
    fi

    aria2c \
        -x 16 -s 16 -k 4M -c \
        --max-tries=5 --retry-wait=5 \
        --auto-file-renaming=false --allow-overwrite=true \
        --summary-interval=20 --console-log-level=warn \
        "${extra_args[@]}" \
        -d "$dir" -o "$filename" "$url" || \
        echo "[WARN] Failed to download $url"
}

dl_gdrive() {
    local dir="$1"
    local file_id="$2"
    echo "[GDOWN] Google Drive ID=$file_id -> $dir"
    (cd "$dir" && "$GDOWN" --continue "$file_id") || \
        echo "[WARN] gdown failed for ID=$file_id (may be rate-limited by Google Drive)"
}

dl_civitai() {
    local dir="$1"
    local model_version_id="$2"
    local file_id="${3:-}"
    local marker="$dir/.civitai_${model_version_id}.done"

    if [ -f "$marker" ]; then
        echo "[SKIP] Civitai model $model_version_id already downloaded."
        return 0
    fi
    if [ -z "${CIVITAI_TOKEN:-}" ]; then
        echo "[WARN] CIVITAI_TOKEN is not set! Skipping Civitai model $model_version_id."
        echo "       Set CIVITAI_TOKEN in Vast.ai Template Environment Variables."
        return 0
    fi

    local url="https://civitai.red/api/download/models/${model_version_id}"
    if [ -n "$file_id" ]; then
        url="${url}?fileId=${file_id}&token=${CIVITAI_TOKEN}"
    else
        url="${url}?token=${CIVITAI_TOKEN}"
    fi

    echo "[CIVITAI] Downloading model version $model_version_id -> $dir"
    # Use curl -fSL -J -O (single GET request) to avoid R2/S3 HEAD 403 errors from wget --content-disposition
    if (cd "$dir" && curl -fSL --retry 3 --retry-delay 5 -J -O "$url" 2>/tmp/civitai_err.txt); then
        touch "$marker"
    else
        local err_msg
        err_msg="$(tr '\n' ' ' < /tmp/civitai_err.txt 2>/dev/null | sed -E 's/token=[A-Za-z0-9_-]+/token=REDACTED/g')"
        echo "[WARN] Failed to download Civitai model $model_version_id ($err_msg)"
    fi
    rm -f /tmp/civitai_err.txt
}

echo "============================================================"
echo "[1/2] Downloading #Model base & upscale models -> $MODELS"
echo "============================================================"

dl_aria2 "$MODELS/grounding-dino" \
    "groundingdino_swint_ogc.pth" \
    "https://huggingface.co/pengxian/grounding-dino/resolve/main/groundingdino_swint_ogc.pth"

dl_aria2 "$MODELS/sam2" \
    "sam2_hiera_large.pt" \
    "https://huggingface.co/facebook/sam2-hiera-large/resolve/main/sam2_hiera_large.pt"

dl_aria2 "$MODELS/clip_vision" \
    "CLIP-ViT-H-14-laion2B-s32B-b79K.safetensors" \
    "https://huggingface.co/Kuvshin/models-moved/resolve/main/CLIP-ViT-H-14-laion2B-s32B-b79K.safetensors"

# Fixed typo from notebook ('shttps://' -> 'https://')
dl_aria2 "$MODELS/upscale_models" \
    "4x-UltraSharp.pth" \
    "https://huggingface.co/lokCX/4x-Ultrasharp/resolve/main/4x-UltraSharp.pth"

dl_gdrive "$MODELS/upscale_models" "1Vx4kqcpPKfUpYSFpK_0XRZ7h64nosraW"
dl_gdrive "$MODELS/upscale_models" "1d3wPbtjFcgCkWAMVFQalOuQHdiNmfc5i"
dl_gdrive "$MODELS/upscale_models" "1_7cmypb7d-GGgGwmWmPg8ugJjOozXrFU"

dl_aria2 "$MODELS/upscale_models" \
    "4xPurePhoto-RealPLSKR.pth" \
    "https://github.com/starinspace/StarinspaceUpscale/releases/download/Models/4xPurePhoto-RealPLSKR.pth"

dl_aria2 "$MODELS/checkpoints" \
    "1xDeH264_realplksr.pth" \
    "https://github.com/Phhofm/models/releases/download/1xDeH264_realplksr/1xDeH264_realplksr.pth"
if [ -s "$MODELS/checkpoints/1xDeH264_realplksr.pth" ] && [ ! -e "$MODELS/upscale_models/1xDeH264_realplksr.pth" ]; then
    ln -s "$MODELS/checkpoints/1xDeH264_realplksr.pth" "$MODELS/upscale_models/1xDeH264_realplksr.pth"
fi

echo "============================================================"
echo "[2/2] Downloading #MiniMax-H3 models -> $MODELS"
echo "============================================================"

# Diffusion model
dl_aria2 "$MODELS/diffusion_models/MiniMaxH3" \
    "Sulphur3_10ErosMax_SingularityV2_TriPRISM_TurboFusion_realism_int8_convrot.safetensors" \
    "https://huggingface.co/OliviaRossi/Minimax-H3-Sulphur3-10Erosmax-SingularityV2-TriPrism-TurboFusion/resolve/main/Sulphur3_10ErosMax_SingularityV2_TriPRISM_TurboFusion_realism_int8_convrot.safetensors"

# Text encoder
dl_aria2 "$MODELS/text_encoders/MiniMaxH3" \
    "qwen3vl_32b_minimax_h3_learned_compact_w4w6int8.safetensors" \
    "https://huggingface.co/LokkenJP/TenEros_Max_optimized_learned/resolve/main/text_encoder/Latest_learned/qwen3vl_32b_minimax_h3_learned_compact_w4w6int8.safetensors"

# VAEs
dl_aria2 "$MODELS/vae/MiniMaxH3" \
    "minimax_h3_audio_vae_fp32.safetensors" \
    "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_audio_vae_fp32.safetensors"

dl_aria2 "$MODELS/vae/MiniMaxH3" \
    "minimax_h3_video_vae_fp16.safetensors" \
    "https://huggingface.co/Comfy-Org/MiniMax-H3/resolve/main/vae/minimax_h3_video_vae_fp16.safetensors"

dl_aria2 "$MODELS/vae/MiniMaxH3" \
    "MiniMax-H3-X2-Detail-v1_int8_convrot.safetensors" \
    "https://huggingface.co/speach1sdef178/MiniMax-H3-X2-Detail-VAE/resolve/main/MiniMax-H3-X2-Detail-v1_int8_convrot.safetensors"

dl_aria2 "$MODELS/vae/MiniMaxH3" \
    "minimax_h3_video_vae_int8_convrot.safetensors" \
    "https://huggingface.co/Kijai/MiniMax-H3-experimental/resolve/main/minimax_h3_video_vae_int8_convrot.safetensors"

# Latent upscalers & TAEH3
dl_aria2 "$MODELS/latent_upscale_models/MiniMaxH3" \
    "minimax_h3_latent_upscaler_3d_conv_v1_fp16.safetensors" \
    "https://huggingface.co/LBH-123-AI/Minimax_h3_latent_Upscaler/resolve/main/minimax_h3_latent_upscaler_3d_conv_v1/minimax_h3_latent_upscaler_3d_conv_v1_fp16.safetensors"

dl_aria2 "$MODELS/latent_upscale_models/MiniMaxH3" \
    "minimax_h3_latent_upscaler_2d_conv_v1_bf16.safetensors" \
    "https://huggingface.co/LBH-123-AI/Minimax_h3_latent_Upscaler/resolve/main/minimax_h3_latent_upscaler_2d_conv_v1/minimax_h3_latent_upscaler_2d_conv_v1_bf16.safetensors"

dl_aria2 "$MODELS/vae_approx" \
    "taeh3_2d_kijai.safetensors" \
    "https://huggingface.co/t8star/Taeh3-Comfy/resolve/main/models/vae_approx/taeh3_2d_kijai.safetensors"

# LoRAs (Hugging Face)
dl_aria2 "$MODELS/loras/MiniMaxH3" \
    "minimax_h3_fl2v_turbo_8step_v1.2_768p_comfyui_bf16.safetensors" \
    "https://huggingface.co/lightx2v/Minimax-h3-Turbo/resolve/main/minimax_h3_fl2v_turbo_8step_v1.2_768p_comfyui_bf16.safetensors"

dl_aria2 "$MODELS/loras/MiniMaxH3" \
    "minimax_h3_ref2v_turbo_fusion_8step_v1.0_comfyui.safetensors" \
    "https://huggingface.co/lightx2v/Minimax-H3-Turbo-Fusion/resolve/main/minimax_h3_ref2v_turbo_fusion_8step_v1.0_comfyui.safetensors"

dl_aria2 "$MODELS/loras/MiniMaxH3" \
    "minimax_h3_turbo_v4_step600.safetensors" \
    "https://huggingface.co/larryvrh/MiniMax-H3-Turbo-Lora/resolve/main/minimax_h3_turbo_v4_step600.safetensors"

dl_aria2 "$MODELS/loras/MiniMaxH3" \
    "minimax_h3_fl2v_turbo_silver_dareties_comfy_full_v3.safetensors" \
    "https://huggingface.co/silveroxides/MiniMax-H3_tests/resolve/main/silver_official_releases/minimax_h3_fl2v_turbo_silver_dareties_comfy_full_v3.safetensors?download=true"

# LoRAs (Civitai - uses CIVITAI_TOKEN env var via curl -J -O)
dl_civitai "$MODELS/loras/MiniMaxH3" "3463587"
dl_civitai "$MODELS/loras/MiniMaxH3" "3463588"
dl_civitai "$MODELS/loras/MiniMaxH3" "3500497" "3412826"
dl_civitai "$MODELS/loras/MiniMaxH3" "3256084" "3139271"
dl_civitai "$MODELS/loras/MiniMaxH3" "3278719" "3162803"
dl_civitai "$MODELS/loras/MiniMaxH3" "3339123" "3225755"
dl_civitai "$MODELS/loras/MiniMaxH3" "3432497" "3328726"
dl_civitai "$MODELS/loras/MiniMaxH3" "3325658" "3211433"

echo "============================================================"
echo "[VL] Downloading Vision/Caption GGUFs (VRAM-aware: Qwen3.5-9B + JoyCaption Beta One)"
echo "============================================================"
QWEN35_GGUF_DIR="$MODELS/LLM/GGUF/HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive"
JOYCAP_QWENVL_DIR="$MODELS/LLM/GGUF/mradermacher/llama-joycaption-beta-one-hf-llava-GGUF"
GPU_VRAM_MIB="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | sort -nr | head -n 1 | tr -dc '0-9' || true)"
GPU_VRAM_MIB="${GPU_VRAM_MIB:-0}"
if [ "$GPU_VRAM_MIB" -ge 20000 ]; then
    QWEN35_GGUF_FILE="Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-Q8_0.gguf"
    JOYCAP_GGUF_FILE="llama-joycaption-beta-one-hf-llava.Q8_0.gguf"
elif [ "$GPU_VRAM_MIB" -ge 14000 ]; then
    QWEN35_GGUF_FILE="Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-Q6_K.gguf"
    JOYCAP_GGUF_FILE="llama-joycaption-beta-one-hf-llava.Q6_K.gguf"
else
    QWEN35_GGUF_FILE="Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-Q4_K_M.gguf"
    JOYCAP_GGUF_FILE="llama-joycaption-beta-one-hf-llava.Q4_K_M.gguf"
fi
echo "[VL] Detected GPU VRAM: ${GPU_VRAM_MIB} MiB -> selected ${QWEN35_GGUF_FILE} + ${JOYCAP_GGUF_FILE}"
dl_aria2 "$QWEN35_GGUF_DIR" \
    "mmproj-Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-BF16.gguf" \
    "https://huggingface.co/HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive/resolve/main/mmproj-Qwen3.5-9B-Uncensored-HauhauCS-Aggressive-BF16.gguf"
dl_aria2 "$QWEN35_GGUF_DIR" \
    "$QWEN35_GGUF_FILE" \
    "https://huggingface.co/HauhauCS/Qwen3.5-9B-Uncensored-HauhauCS-Aggressive/resolve/main/${QWEN35_GGUF_FILE}"

# JoyCaption Beta One GGUF (shared between ComfyUI-JoyCaption & patched ComfyUI-QwenVL via 0-byte symlinks)
JOYCAP_MMPROJ="llama-joycaption-beta-one-llava-mmproj-model-f16.gguf"
dl_aria2 "$MODELS/LLM/GGUF" \
    "$JOYCAP_MMPROJ" \
    "https://huggingface.co/concedo/llama-joycaption-beta-one-hf-llava-mmproj-gguf/resolve/main/${JOYCAP_MMPROJ}"
dl_aria2 "$MODELS/LLM/GGUF" \
    "$JOYCAP_GGUF_FILE" \
    "https://huggingface.co/mradermacher/llama-joycaption-beta-one-hf-llava-GGUF/resolve/main/${JOYCAP_GGUF_FILE}"
mkdir -p "$JOYCAP_QWENVL_DIR"
[ -s "$MODELS/LLM/GGUF/${JOYCAP_GGUF_FILE}" ] && ln -sfn "$MODELS/LLM/GGUF/${JOYCAP_GGUF_FILE}" "$JOYCAP_QWENVL_DIR/${JOYCAP_GGUF_FILE}"
[ -s "$MODELS/LLM/GGUF/${JOYCAP_MMPROJ}" ] && ln -sfn "$MODELS/LLM/GGUF/${JOYCAP_MMPROJ}" "$JOYCAP_QWENVL_DIR/${JOYCAP_MMPROJ}"

echo "============================================================"
echo "[download-models] All downloads finished! Press 'R' in ComfyUI to refresh models."
echo "============================================================"
df -h /workspace /storage
