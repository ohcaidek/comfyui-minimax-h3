# syntax=docker/dockerfile:1
ARG BASE_IMAGE=vastai/base-image:cuda-12.8.1-auto
FROM ${BASE_IMAGE}

ARG TORCH_INDEX_URL=https://download.pytorch.org/whl/cu128
ARG COMFYUI_REF=master

ENV DEBIAN_FRONTEND=noninteractive \
    PYTHONUNBUFFERED=1 \
    PIP_NO_CACHE_DIR=1 \
    UV_NO_CACHE=1 \
    TORCH_INDEX_URL=${TORCH_INDEX_URL} \
    HF_HUB_ENABLE_HF_TRANSFER=1 \
    PYTORCH_CUDA_ALLOC_CONF=expandable_segments:True \
    COMFYUI_PORT=18188 \
    COMFYUI_ARGS="" \
    AUTO_DOWNLOAD_MODELS=true

USER root

# ------------------------------------------------------------
# 1. System dependencies (Ubuntu 24.04 uses libglib2.0-0t64)
# ------------------------------------------------------------
RUN apt-get update && \
    GLIB_PKG=$(apt-cache show libglib2.0-0t64 >/dev/null 2>&1 && echo libglib2.0-0t64 || echo libglib2.0-0) && \
    apt-get install -y --no-install-recommends \
        git git-lfs wget curl aria2 rsync ffmpeg ca-certificates \
        build-essential cmake ninja-build pkg-config \
        libgl1 "${GLIB_PKG}" libsm6 libxext6 libxrender1 \
        python3 python3-venv python3-dev \
    && git lfs install \
    && rm -rf /var/lib/apt/lists/*

# Install uv if not already provided by base image
RUN command -v uv >/dev/null 2>&1 || \
    curl -LsSf https://astral.sh/uv/install.sh | env UV_INSTALL_DIR=/usr/local/bin sh

# ------------------------------------------------------------
# 2. Dedicated Python 3.12 venv OUTSIDE /storage (/opt/comfy-venv)
#    Saves ~10 GB on your 35 GB persistent /storage volume!
# ------------------------------------------------------------
RUN uv venv --python 3.12 /opt/comfy-venv && \
    uv pip install --python /opt/comfy-venv/bin/python \
        --index-url "${TORCH_INDEX_URL}" \
        torch torchvision torchaudio && \
    uv pip freeze --python /opt/comfy-venv/bin/python \
        | grep -iE '^(torch|torchvision|torchaudio|triton)==' \
        > /opt/torch-constraints.txt && \
    uv pip install --python /opt/comfy-venv/bin/python \
        --extra-index-url "${TORCH_INDEX_URL}" --index-strategy unsafe-best-match \
        -c /opt/torch-constraints.txt \
        comfy-kitchen av gdown hf_transfer huggingface_hub \
        onnxruntime-gpu sentencepiece protobuf einops && \
    uv pip freeze --python /opt/comfy-venv/bin/python \
        | grep -iE '^(torch|torchvision|torchaudio|comfy-kitchen|triton)==' \
        > /opt/torch-constraints.txt && \
    cat /opt/torch-constraints.txt

# ------------------------------------------------------------
# 3. Clone ComfyUI seed into /opt/ComfyUI-seed
#    (Synced into /storage/ComfyUI on first boot -> safe with /storage Volume!)
# ------------------------------------------------------------
RUN git clone --depth 1 --branch "${COMFYUI_REF}" \
        https://github.com/Comfy-Org/ComfyUI.git /opt/ComfyUI-seed && \
    uv pip install --python /opt/comfy-venv/bin/python \
        --extra-index-url "${TORCH_INDEX_URL}" --index-strategy unsafe-best-match \
        -c /opt/torch-constraints.txt \
        -r /opt/ComfyUI-seed/requirements.txt

# ------------------------------------------------------------
# 4. Clone & install ALL custom nodes from nodes.txt
# ------------------------------------------------------------
COPY nodes.txt /opt/nodes.txt
COPY scripts/install-nodes.sh /opt/install-nodes.sh
RUN sed -i 's/\r$//' /opt/nodes.txt /opt/install-nodes.sh && \
    chmod +x /opt/install-nodes.sh && \
    /opt/install-nodes.sh

# Pre-configure ComfyUI-Manager security_level = weak & allow flagged CNR packs on private Vast.ai pods
RUN mkdir -p /opt/ComfyUI-seed/user/__manager && \
    printf "[default]\nsecurity_level = weak\nallow_flagged_nodepack_install = true\n" > /opt/ComfyUI-seed/user/__manager/config.ini

# ------------------------------------------------------------
# 5. Bundled workflows, boot hooks, Supervisor & auto-downloader (fast-rebuild layer)
# ------------------------------------------------------------
COPY workflows/ /opt/ComfyUI-seed/user/default/workflows/
COPY config/extra_model_paths.yaml /opt/ComfyUI-seed/extra_model_paths.yaml
COPY config/comfyui.conf /etc/supervisor/conf.d/comfyui.conf
COPY config/60-comfy-bootstrap.sh /etc/vast_boot.d/60-comfy-bootstrap.sh
COPY scripts/comfy-bootstrap.sh /usr/local/bin/comfy-bootstrap.sh
COPY scripts/download-models.sh /usr/local/bin/download-models.sh
COPY scripts/start-comfyui.sh /usr/local/bin/start-comfyui.sh

RUN sed -i 's/\r$//' \
        /opt/ComfyUI-seed/extra_model_paths.yaml \
        /etc/supervisor/conf.d/comfyui.conf \
        /etc/vast_boot.d/60-comfy-bootstrap.sh \
        /usr/local/bin/comfy-bootstrap.sh \
        /usr/local/bin/download-models.sh \
        /usr/local/bin/start-comfyui.sh && \
    chmod +x \
        /etc/vast_boot.d/60-comfy-bootstrap.sh \
        /usr/local/bin/comfy-bootstrap.sh \
        /usr/local/bin/download-models.sh \
        /usr/local/bin/start-comfyui.sh && \
    mkdir -p /workspace/tmp /workspace/logs

ENV TMPDIR=/workspace/tmp
