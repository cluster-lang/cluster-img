// CLI option parsing and help text for cluster-img.

import std.strings
import std.sysutil
import src.binbuf

model ImgOptions:
    mode: string
    input_path: string
    out_path: string
    out_dir: string
    recursive: bool
    format: string
    quality: int
    method: int
    lossless: bool
    width: int
    height: int
    fit: string
    gravity: string
    allow_upscale: bool
    crop_x: int
    crop_y: int
    crop_w: int
    crop_h: int
    responsive_widths: vector[int]
    emit_html: bool
    wm_image: string
    wm_text: string
    wm_pos: string
    wm_opacity: int
    wm_scale: int
    wm_text_scale: int
    wm_margin: int
    wm_r: int
    wm_g: int
    wm_b: int
    wm_pill: bool
    strip_meta: bool
    json_out: bool
    quiet: bool
    show_help: bool
    show_version: bool
    err: string

fn opt_default() -> ImgOptions:
    return ImgOptions(
        mode: "convert",
        input_path: "",
        out_path: "",
        out_dir: "",
        recursive: false,
        format: "webp",
        quality: 82,
        method: 4,
        lossless: false,
        width: 0,
        height: 0,
        fit: "contain",
        gravity: "center",
        allow_upscale: false,
        crop_x: -1,
        crop_y: -1,
        crop_w: 0,
        crop_h: 0,
        responsive_widths: vector[int](),
        emit_html: false,
        wm_image: "",
        wm_text: "",
        wm_pos: "br",
        wm_opacity: 45,
        wm_scale: 15,
        wm_text_scale: 2,
        wm_margin: 16,
        wm_r: 255,
        wm_g: 255,
        wm_b: 255,
        wm_pill: true,
        strip_meta: true,
        json_out: false,
        quiet: false,
        show_help: false,
        show_version: false,
        err: ""
    )

fn opt_parse_int(s: string, fallback: int) -> int:
    n := str_len(s)
    if n == 0:
        return fallback
    mut i := 0
    mut neg := false
    if str_byte(s, 0) == 45:
        neg = true
        i = 1
    if i >= n:
        return fallback
    mut acc := 0
    while i < n:
        b := str_byte(s, i)
        if b < 48 or b > 57:
            return fallback
        acc = acc * 10 + (b - 48)
        i += 1
    return if neg: -acc else: acc

fn opt_parse_int_list(s: string) -> vector[int]:
    mut out := vector[int]()
    n := str_len(s)
    mut i := 0
    while i < n:
        mut j := i
        while j < n and str_byte(s, j) != 44:
            j += 1
        part := str_slice(s, i, j)
        v := opt_parse_int(part, 0)
        if v > 0:
            out.push(v)
        i = j + 1
    return out

fn opt_parse_hex_rgb(hex: string) -> (int, int, int):
    mut s := hex
    if str_len(s) > 0 and str_byte(s, 0) == 35:
        s = str_slice(s, 1, str_len(s))
    if str_len(s) != 6:
        return (255, 255, 255)
    mut vals := vector[int]()
    mut i := 0
    while i < 6:
        b := str_byte(s, i)
        mut d := 0
        if b >= 48 and b <= 57:
            d = b - 48
        elif b >= 65 and b <= 70:
            d = 10 + (b - 65)
        elif b >= 97 and b <= 102:
            d = 10 + (b - 97)
        vals.push(d)
        i += 1
    return (vals[0] * 16 + vals[1], vals[2] * 16 + vals[3], vals[4] * 16 + vals[5])

fn opt_parse_crop(s: string) -> (int, int, int, int):
    parts := opt_parse_int_list(s)
    if list_size(parts) != 4:
        return (-1, -1, 0, 0)
    return (parts[0], parts[1], parts[2], parts[3])

fn print_usage():
    println("cluster-img v1.0.0 - Pure-Cluster Full Media Pipeline CLI")
    println("")
    println("Usage:")
    println("  cluster-img <input> [options]")
    println("  cluster-img inspect <file> [--json]")
    println("  cluster-img strip <input> [-o <out> | --out-dir <dir>]")
    println("  cluster-img svg-min <input.svg> [-o <out.svg>]")
    println("  cluster-img                     (interactive wizard)")
    println("")
    println("Output & Encoding:")
    println("  -f, --format <webp|png|jpg|auto>   Output format (default: webp)")
    println("  -q, --quality <1..100>             Lossy quality for WebP/JPEG (default: 82)")
    println("  --lossless                         Use lossless WebP (VP8L)")
    println("  -o, --out <path>                   Output file path (single file)")
    println("  --out-dir <dir>                    Output directory (batch / responsive)")
    println("  -r, --recursive                    Recurse into subdirectories")
    println("")
    println("Resize, Crop & Responsive:")
    println("  -w, --width <px>                   Target width")
    println("  -h, --height <px>                  Target height")
    println("  --fit <contain|cover|fill>         Resize fit mode (default: contain)")
    println("  --gravity <center|top|bottom|left|right>  Crop anchor for cover (default: center)")
    println("  --upscale                          Allow enlarging smaller images")
    println("  --crop <x,y,w,h>                   Crop pixel region before resize")
    println("  --responsive [w1,w2,...]           Generate responsive srcset (default: 320,640,1280)")
    println("  --html                             Print <picture>/srcset HTML snippet")
    println("")
    println("Watermark & Privacy:")
    println("  --watermark <img_path>             Overlay PNG/WebP/JPEG watermark image")
    println("  --wm-text <text>                   Overlay built-in bitmap text watermark")
    println("  --wm-pos <br|bl|tr|tl|center|tile> Watermark position (default: br)")
    println("  --wm-opacity <0..100>              Watermark opacity % (default: 45)")
    println("  --wm-scale <pct>                   Image watermark width % (default: 15)")
    println("  --wm-text-scale <px>               Text glyph pixel scale (default: 2)")
    println("  --wm-color <#RRGGBB>               Text color (default: #FFFFFF)")
    println("  --wm-no-pill                       Disable dark backdrop pill behind text")
    println("  --keep-meta                        Keep EXIF/ICCP/XMP metadata in WebP")
    println("  --strip-only                       Losslessly strip EXIF/XMP/COM without re-encoding")
    println("  --svg-min                          Minify SVG file(s)")
    println("  --json                             Emit JSON report")
    println("  --quiet                            Minimal output")
    println("  --help, --version                  Show help or version")

fn parse_options() -> ImgOptions:
    mut opt := opt_default()
    argc := sys_argc()
    if argc == 0:
        return opt

    mut i := 0
    while i < argc:
        a := sys_arg(i)
        if a == "--help" or a == "-H":
            opt.show_help = true
            return opt
        elif a == "--version" or a == "-V":
            opt.show_version = true
            return opt
        elif a == "inspect" and opt.input_path == "" and opt.mode == "convert":
            opt.mode = "inspect"
        elif a == "strip" and opt.input_path == "" and opt.mode == "convert":
            opt.mode = "strip"
        elif a == "svg-min" and opt.input_path == "" and opt.mode == "convert":
            opt.mode = "svg-min"
        elif a == "--strip-only":
            opt.mode = "strip"
        elif a == "--svg-min":
            opt.mode = "svg-min"
        elif a == "-r" or a == "--recursive":
            opt.recursive = true
        elif a == "--lossless":
            opt.lossless = true
        elif a == "--upscale":
            opt.allow_upscale = true
        elif a == "--html":
            opt.emit_html = true
        elif a == "--wm-no-pill":
            opt.wm_pill = false
        elif a == "--keep-meta":
            opt.strip_meta = false
        elif a == "--json":
            opt.json_out = true
        elif a == "--quiet":
            opt.quiet = true
        elif a == "--responsive":
            opt.mode = "responsive"
            if i + 1 < argc:
                nxt := sys_arg(i + 1)
                if str_len(nxt) > 0 and str_byte(nxt, 0) >= 48 and str_byte(nxt, 0) <= 57:
                    i += 1
                    opt.responsive_widths = opt_parse_int_list(nxt)
            if list_size(opt.responsive_widths) == 0:
                opt.responsive_widths = [320, 640, 1280]
        elif (a == "-f" or a == "--format") and i + 1 < argc:
            i += 1
            opt.format = str_to_lower(sys_arg(i))
        elif (a == "-q" or a == "--quality") and i + 1 < argc:
            i += 1
            opt.quality = opt_parse_int(sys_arg(i), 82)
        elif (a == "-m" or a == "--method") and i + 1 < argc:
            i += 1
            opt.method = opt_parse_int(sys_arg(i), 4)
        elif (a == "-o" or a == "--out") and i + 1 < argc:
            i += 1
            opt.out_path = sys_arg(i)
        elif a == "--out-dir" and i + 1 < argc:
            i += 1
            opt.out_dir = sys_arg(i)
        elif (a == "-w" or a == "--width") and i + 1 < argc:
            i += 1
            opt.width = opt_parse_int(sys_arg(i), 0)
        elif (a == "-h" or a == "--height") and i + 1 < argc:
            i += 1
            opt.height = opt_parse_int(sys_arg(i), 0)
        elif a == "--fit" and i + 1 < argc:
            i += 1
            opt.fit = str_to_lower(sys_arg(i))
        elif a == "--gravity" and i + 1 < argc:
            i += 1
            opt.gravity = str_to_lower(sys_arg(i))
        elif a == "--crop" and i + 1 < argc:
            i += 1
            (cx, cy, cw, ch) := opt_parse_crop(sys_arg(i))
            opt.crop_x = cx
            opt.crop_y = cy
            opt.crop_w = cw
            opt.crop_h = ch
        elif a == "--watermark" and i + 1 < argc:
            i += 1
            opt.wm_image = sys_arg(i)
        elif a == "--wm-text" and i + 1 < argc:
            i += 1
            opt.wm_text = sys_arg(i)
        elif a == "--wm-pos" and i + 1 < argc:
            i += 1
            opt.wm_pos = str_to_lower(sys_arg(i))
        elif a == "--wm-opacity" and i + 1 < argc:
            i += 1
            opt.wm_opacity = opt_parse_int(sys_arg(i), 45)
        elif a == "--wm-scale" and i + 1 < argc:
            i += 1
            opt.wm_scale = opt_parse_int(sys_arg(i), 15)
        elif a == "--wm-text-scale" and i + 1 < argc:
            i += 1
            opt.wm_text_scale = opt_parse_int(sys_arg(i), 2)
        elif a == "--wm-margin" and i + 1 < argc:
            i += 1
            opt.wm_margin = opt_parse_int(sys_arg(i), 16)
        elif a == "--wm-color" and i + 1 < argc:
            i += 1
            (r, g, b) := opt_parse_hex_rgb(sys_arg(i))
            opt.wm_r = r
            opt.wm_g = g
            opt.wm_b = b
        elif str_len(a) > 0 and str_byte(a, 0) != 45:
            if opt.input_path == "":
                opt.input_path = a
            elif opt.out_path == "":
                opt.out_path = a
        else:
            opt.err = "Unknown or incomplete option: " + a
            return opt
        i += 1
    return opt
