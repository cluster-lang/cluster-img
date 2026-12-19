# `cluster-img` Benchmark

Measured on Linux (`x86_64`), comparing the standalone **628 KB** pure-Cluster `bin/cluster-img` binary (`--llvm -O2`, zero runtime dependencies) against **Python 3 + Pillow 11.1.0** (`libjpeg-turbo` / `libwebp` / `zlib`) and Google's **`cwebp`** (`libwebp`).

## 1. Real-Photo Benchmark (`Jama_Masjid,_Delhi.jpg`, 1280×908, 226,445 B, 5 runs each)

| Task | `cluster-img` | Python Pillow 11.1.0 | `cwebp` (`libwebp`) | Winner / Notes |
| --- | --- | --- | --- | --- |
| **JPG → JPG (`q=85`, 1280×908)** | **59.63 ms** min / **60.29 ms** avg<br>**219,813 B** · **43.32 dB** PSNR | 60.19 ms min / 61.60 ms avg<br>220,863 B · 42.66 dB PSNR | — | **`cluster-img` wins all 3**: faster, smaller, and +0.66 dB higher PSNR (4:2:0 + Loeffler FDCT + 2-pass Huffman) |
| **JPG → PNG (1280×908)** | **122.44 ms** min / **124.54 ms** avg<br>**1,060,884 B** | 166.21 ms min / 168.12 ms avg<br>1,139,452 B | — | **`cluster-img` wins both**: **26% faster** and **6.9% smaller** than `zlib` (adaptive 5-filter + dynamic DEFLATE) |
| **Resize `640w` WebP (`q=82`)** | **102.11 ms** min / **104.15 ms** avg<br>**34,766 B** | 107.13 ms min / 109.05 ms avg<br>38,904 B | 137.77 ms min / 141.14 ms avg<br>37,696 B | **`cluster-img` wins both**: fastest and smallest |
| **JPG → WebP (`q=82`, 1280×908)** | 275.32 ms min / 280.32 ms avg<br>149,502 B · 36.94 dB PSNR | **162.78 ms** min / **165.29 ms** avg<br>150,604 B · **38.57 dB** PSNR | 269.87 ms min / 272.14 ms avg<br>**146,214 B** · 38.44 dB PSNR | `cluster-img` matches `cwebp` speed and beats Pillow size; `libwebp` SIMD leads on throughput/PSNR |
| **Lossless Metadata Strip (`strip`)** | **0.96 ms** min / **1.09 ms** avg<br>**225,903 B** (no re-encode) | Cannot strip losslessly | — | Sub-millisecond zero-loss segment stripping |

## 2. Synthetic & Pipeline Assets (`examples/`, 1600×1000, 5 runs each)

| Task | `cluster-img` (min / avg) | Python Pillow cold process (min / avg) | Notes |
| --- | --- | --- | --- |
| Resize `1600×1000` PNG → `800w` WebP (`q=80`) | **83.80 ms / 85.80 ms** | 110.45 ms / 114.84 ms | Pure Cluster PNG decode + area-box downscale + VP8 encode |
| Lossless JPEG EXIF/COM strip (`1600×1000`) | **0.73 ms / 9.14 ms** | — | Zero re-encoding; strips `APP1`–`APP15` & `COM` markers |
| SVG Minify (`887 B → 223 B`, `-74%`) | **2.35 ms / 2.45 ms** | — | Strips XML prolog, comments, `<metadata>`, Inkscape/Sodipodi attrs |

## 3. Footprint & Deployment Comparison

| Metric | `cluster-img` | Python + Pillow + `cwebp` + `svgo` + `exiftool` |
| --- | --- | --- |
| Binary / Runtime Size | **628 KB** (`cluster-img`) / **972 KB** (`cluster-img.exe`) | 100+ MB (Python/Node + shared C libs) |
| External Dependencies | **0** | `python3`, `Pillow`, `libwebp`, `libjpeg`, `zlib`, `node`, `svgo`, `perl`/`exiftool` |
| Cold-Start Overhead | **~0 ms** | ~40–60 ms (Python/Node interpreter startup) |
| Privacy Default | Strips EXIF/GPS/XMP by default | Must explicitly strip metadata |
