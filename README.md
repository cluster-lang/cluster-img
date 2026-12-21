# `cluster-img`

> **Status:** This project is under active development — new features will be continuously added over time, and it is **ready for testing and real-world use**.

A standalone, zero-dependency, pure-Cluster full media pipeline CLI (`616 KB` native Linux binary, `949 KB` Windows `.exe`) for web, CMS, and static-site asset optimization.

## Features

- **Multi-Format Decode & Encode (Pure Cluster, Zero C/Python/Node Deps):**
  - **Decode:** PNG, JPEG, WebP (VP8 & VP8L), GIF, BMP, TIFF, SVG
  - **Encode:** WebP (lossy VP8 & lossless VP8L), PNG (24-bit RGB / 32-bit RGBA), JPEG (Baseline JFIF 4:4:4, quality `1–100`), Minified SVG
- **Smart Resize & Crop:**
  - `--width`, `--height`, `--fit <contain|cover|fill>`, `--gravity <center|top|bottom|left|right>`, `--crop <x,y,w,h>`, `--upscale`
  - Area-box resampling for crisp downscaling + 12-bit fixed-point bilinear upscaling
- **Responsive Thumbnail Sets (`--responsive`):**
  - Generates `name-320w.webp`, `name-640w.webp`, `name-1280w.webp` (or custom breakpoints) and emits ready-to-paste HTML `<img srcset="...">` with `--html`
- **Image & Text Watermarking:**
  - Overlay PNG/WebP/JPEG logos (`--watermark logo.png --wm-pos br --wm-opacity 45 --wm-scale 15`)
  - Overlay built-in 5×7 bitmap text badges with optional backdrop pill (`--wm-text "© TMP News" --wm-pos tl --wm-color "#FACC15"`)
  - Corner, center, and tiled placement (`br`, `bl`, `tr`, `tl`, `center`, `tile`)
- **Privacy EXIF / Metadata Stripping:**
  - Re-encoded outputs strip EXIF/GPS/XMP by default (pass `--keep-meta` to retain metadata in WebP)
  - `cluster-img strip <file>` losslessly strips JPEG (`APP1`–`APP15`, `COM`), PNG (`eXIf`, `tEXt`, `zTXt`, `iTXt`, `tIME`), and WebP (`EXIF`, `XMP `) without re-encoding pixels
- **SVG Minifier (`svg-min`):**
  - Strips XML declarations, `DOCTYPE`, comments, `<metadata>`, Inkscape/Sodipodi/Illustrator clutter attributes, empty `<g>` groups, and redundant whitespace
- **Inspection & Interactive Wizard:**
  - `cluster-img inspect <file> [--json]` reports format, dimensions, alpha, file size, and EXIF/ICC/XMP byte counts
  - Run `cluster-img` with no arguments for the interactive wizard

## Quick Examples

```bash
# Convert and resize to 800px wide WebP (EXIF stripped by default)
./bin/cluster-img photo.jpg -w 800 -q 82 -o photo-800.webp

# Square cover crop with center gravity to JPEG
./bin/cluster-img photo.png -w 400 -h 400 --fit cover --gravity center -f jpg -o avatar.jpg

# Generate responsive srcset images + HTML tag
./bin/cluster-img hero.png --responsive 320,640,1280 --out-dir dist/img --html

# Add a corner image or text watermark
./bin/cluster-img photo.jpg -w 1200 --watermark logo.png --wm-pos br --wm-opacity 50 -o out.webp
./bin/cluster-img photo.jpg -w 1200 --wm-text "TMP NEWS" --wm-pos tl --wm-color "#FACC15" -o out.webp

# Losslessly strip EXIF/GPS metadata from JPEG/PNG/WebP
./bin/cluster-img strip camera_photo.jpg -o clean.jpg

# Minify an SVG
./bin/cluster-img svg-min icon.svg -o icon.min.svg

# Inspect metadata & dimensions as JSON
./bin/cluster-img inspect camera_photo.jpg --json
```

## Build & Test

```bash
# Build native LLVM -O2 binary
cl build src/main.cl --llvm -O2 -o bin/cluster-img

# Build CL-IL binary
cl build src/main.cl -o bin/cluster-img-clil

# Run full verification suite
bash tests/run_all.sh
```

See [benchmark.md](benchmark.md) for performance measurements against Python Pillow.
