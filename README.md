# Vast.ai ComfyUI + MiniMax-H3 Docker Image (RTX 5090 + 35GB `/storage` Volume)

## Kiến trúc lưu trữ (Kịch bản B — tối ưu cho ổ `/storage` 35 GB)

| Vị trí | Nằm ở đâu | Dung lượng ước tính | Lưu trữ gì |
| :--- | :--- | :--- | :--- |
| `/opt/comfy-venv` | Trong Docker Image | ~10–12 GB (**0 GB** trên `/storage`) | Python 3.12 + PyTorch `cu128` (RTX 5090) + `comfy-kitchen` + toàn bộ thư viện của 45 custom nodes |
| `/storage/ComfyUI` | **Vast.ai Volume 35 GB** (bền vững) | ~2–4 GB (dư > 30 GB!) | Code ComfyUI + 45 custom nodes + workflow/settings/output của bạn + symlink `venv` & `models` |
| `/workspace/ComfyUI/models` | **Ổ tạm của Instance** (mất khi hủy máy) | ~65–80 GB | Toàn bộ 24 thư mục từ `#Model` + model `#Model` + model `#MiniMax-H3` (tự động tải lại mỗi lần thuê máy mới) |
| `/workspace/tmp` | **Ổ tạm của Instance** | Tạm thời | Biến `TMPDIR` cho `Lokken-VideoTools` / PyAV |

---

## 1. Build & Push Docker Image

### Cách A: Build trên Windows (Docker Desktop) và đẩy lên GHCR (`ghcr.io`) hoặc Docker Hub

```powershell
# Đăng nhập GitHub Container Registry (cần Personal Access Token quyền write:packages)
docker login ghcr.io -u <GITHUB_USERNAME>

# Build cho kiến trúc linux/amd64
docker build --platform linux/amd64 -t ghcr.io/<GITHUB_USERNAME>/comfyui-minimax-h3:latest .

# Push lên registry
docker push ghcr.io/<GITHUB_USERNAME>/comfyui-minimax-h3:latest
```

*(Nếu muốn dùng PyTorch CUDA 13.0 trên driver >= 580, thêm `--build-arg TORCH_INDEX_URL=https://download.pytorch.org/whl/cu130`.)*

### Cách B: Build trực tiếp trên 1 máy Vast.ai giá rẻ (nhanh nhất, không tốn mạng nhà)
Thuê 1 instance có Docker-in-Docker hoặc máy VPS Linux (tốn vài xu), copy thư mục này lên rồi chạy đúng 3 lệnh `docker login` / `docker build` / `docker push` ở trên.

---

## 2. Cấu hình Template trên Vast.ai

Vào **Vast.ai Console → Templates → Create**:

1. **Image Path:** `ghcr.io/<GITHUB_USERNAME>/comfyui-minimax-h3:latest`
   *(Nếu để Private repo trên GHCR, điền thêm Docker Repository Auth: Server `ghcr.io`, Username & GitHub PAT.)*
2. **Launch Mode:** Chọn **`Jupyter + SSH`** và **bỏ chọn `Use Jupyter Lab interface`** (để Vast.ai hiện nút **Open / Instance Portal** và dùng trực tiếp `entrypoint.sh` của `vastai/base-image` thay vì bọc lớp `/jupyter`).
3. **Docker Options:**
   ```text
   -p 1111:1111 -p 8080:8080 -p 8188:8188 -e OPEN_BUTTON_PORT="1111" -e OPEN_BUTTON_TOKEN="1" -e JUPYTER_DIR="/" -e DATA_DIRECTORY="/workspace/" -e PORTAL_CONFIG="localhost:1111:11111:/:Instance Portal|localhost:8188:18188:/:ComfyUI|localhost:8080:18080:/:Jupyter|localhost:8080:18080:/terminals/1:Jupyter Terminal" -e CIVITAI_TOKEN="<token_civitai_của_bạn>" -e AUTO_DOWNLOAD_MODELS="true"
   ```
   *(Tùy chọn thêm `-e HF_TOKEN="..."` nếu tải model gated trên Hugging Face, hoặc đổi `AUTO_DOWNLOAD_MODELS="false"` nếu muốn bỏ qua tự tải model lúc boot.)*
4. **Disk Space (ổ tạm của instance):** Đặt **>= 200 GB** (khuyên dùng **220–250 GB** để chứa ~20 GB image + ~75 GB models + video tạm trong `/workspace/tmp`).
5. **Volume Mount (khi thuê máy):** Gắn **Vast.ai Volume 35 GB** của bạn vào mount path **`/storage`**.
6. **GPU Filter:** RTX 5090, CUDA >= 12.8 (Driver >= 570).

---

## 3. Vận hành khi máy vừa khởi động

- **ComfyUI mở ngay sau ~15 giây** trong **Instance Portal** (cổng `8188` → nội bộ `18188`).
- Đồng thời dịch vụ nền **`model-downloader`** tự chạy song song để tải toàn bộ `#Model` + `#MiniMax-H3` vào `/workspace/ComfyUI/models` bằng `aria2c -x 16`.
- Theo dõi tiến độ tải model trực tiếp trong terminal:
  ```bash
  tail -f /workspace/logs/download-models.log
  ```
- Theo dõi log ComfyUI hoặc restart ComfyUI:
  ```bash
  tail -f /workspace/logs/comfyui.log
  supervisorctl restart comfyui
  ```
- Khi log báo `All downloads finished!`, nhấn phím **`R`** trong giao diện ComfyUI để nạp danh sách model mới.

---

## Ghi chú các điểm đã tối ưu từ `comfyuizz 2.ipynb`
- Đã ghim chặt `torch`, `torchvision`, `torchaudio`, `comfy-kitchen` qua `/opt/torch-constraints.txt` để 45 custom nodes không làm hạ cấp PyTorch RTX 5090.
- Đã tách 2 bản `ComfyUI-MiniMaxH3_LatentUpscaler` thành 2 thư mục riêng (`_Tr1dae` và `_TripleHeadedMonkey`) để cài được cả hai cùng lúc không lỗi trùng thư mục. *(Lưu ý: nếu cả 2 fork đăng ký trùng tên node nội bộ trong ComfyUI, bạn chỉ cần xóa 1 thư mục trong `/storage/ComfyUI/custom_nodes/`.)*
- Đã sửa lỗi typo `shttps://` ở link `4x-UltraSharp.pth`, sửa lỗi thư mục lồng `vae_approx/vae_approx`, bỏ trùng `KJNodes` & `rgthree-comfy`, và tách `CIVITAI_TOKEN` ra biến môi trường để không lộ token trong image.
