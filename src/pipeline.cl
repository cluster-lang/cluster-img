// Core media pipeline: inspect, metadata strip, SVG minify, resize/crop, watermark, responsive srcset, and multi-format encode.

import std.sysutil
import std.strings
import src.binbuf
import src.paths
import src.files
import src.image
import src.decpng
import src.decjpg
import src.decgif
import src.decbmp
import src.dectiff
import src.decwebp
import src.encwebp
import src.encpng
import src.encjpg
import src.resize
import src.watermark
import src.meta_strip
import src.svg_min
import src.options

fn detect_format_tag(data: string, path: string) -> string:
    n := str_len(data)
    if n >= 4:
        b0 := byte_at(data, 0)
        b1 := byte_at(data, 1)
        if b0 == 137 and b1 == 80 and byte_at(data, 2) == 78 and byte_at(data, 3) == 71:
            return "png"
        if b0 == 255 and b1 == 216:
            return "jpg"
        if img_tag4(data, 0) == "GIF8":
            return "gif"
        if b0 == 66 and b1 == 77:
            return "bmp"
        if (b0 == 73 and b1 == 73 and img_u16le(data, 2) == 42) or (b0 == 77 and b1 == 77 and img_u16be(data, 2) == 42):
            return "tiff"
        if n >= 12 and img_tag4(data, 0) == "RIFF" and img_tag4(data, 8) == "WEBP":
            return "webp"
    ext := p_lower_ext(path)
    if ext == ".svg":
        return "svg"
    if ext == ".jpeg" or ext == ".jpg":
        return "jpg"
    if ext == ".png":
        return "png"
    if ext == ".webp":
        return "webp"
    if ext == ".gif":
        return "gif"
    if ext == ".bmp":
        return "bmp"
    if ext == ".tif" or ext == ".tiff":
        return "tiff"
    return "unknown"

fn decode_raster_file(path: string) -> RawImage:
    data := img_read_file(path)
    if str_len(data) < 12:
        return img_fail("empty or unreadable image")
    fmt := detect_format_tag(data, path)
    if fmt == "png":
        return dec_png_bytes(data)
    if fmt == "jpg":
        return dec_jpg_bytes(data)
    if fmt == "gif":
        return dec_gif_bytes(data)
    if fmt == "bmp":
        return dec_bmp_bytes(data)
    if fmt == "tiff":
        return dec_tiff_bytes(data)
    if fmt == "webp":
        return dec_webp_bytes(data)
    return img_fail("unsupported raster format: " + fmt)

fn resolve_target_format(fmt_opt: string, in_path: string) -> string:
    if fmt_opt == "png" or fmt_opt == "jpg" or fmt_opt == "jpeg" or fmt_opt == "webp":
        return if fmt_opt == "jpeg": "jpg" else: fmt_opt
    if fmt_opt == "auto":
        ext := p_lower_ext(in_path)
        if ext == ".png":
            return "png"
        if ext == ".jpg" or ext == ".jpeg":
            return "jpg"
    return "webp"

fn encode_raster_file(img: RawImage, out_path: string, fmt: string, quality: int, method: int, lossless: bool) -> int:
    if fmt == "png":
        return enc_write_png(img, out_path)
    if fmt == "jpg":
        return enc_write_jpg(img, out_path, quality)
    lossless_i := if lossless: 1 else: 0
    return enc_write_webp(img, out_path, quality, method, lossless_i)

fn ensure_parent_dir(out_path: string):
    d := p_dirname(out_path)
    if d != "" and d != ".":
        fs_mkdir_p(d)

fn run_inspect(path: string, json_out: bool) -> int:
    if file_exists(path) == 0:
        println("Error: file not found: " + path)
        return 1
    data := img_read_file(path)
    fsize := str_len(data)
    fmt := detect_format_tag(data, path)
    if fmt == "svg":
        if json_out:
            println("{\"path\":\"" + path + "\",\"format\":\"svg\",\"bytes\":" + str(fsize) + "}")
        else:
            println("File:   " + path)
            println("Format: SVG")
            println("Size:   " + str(fsize) + " bytes")
        return 0

    im := decode_raster_file(path)
    if im.ok == 0:
        println("Error inspecting " + path + ": " + im.err)
        return 1
    exif_n := str_len(im.exif_bytes)
    iccp_n := str_len(im.iccp_bytes)
    xmp_n := str_len(im.xmp_bytes)
    if im.rgba != null:
        mem_free(im.rgba)

    if json_out:
        println("{\"path\":\"" + path + "\",\"format\":\"" + fmt + "\",\"width\":" + str(im.width) + ",\"height\":" + str(im.height) + ",\"has_alpha\":" + (if im.has_alpha != 0: "true" else: "false") + ",\"bytes\":" + str(fsize) + ",\"exif_bytes\":" + str(exif_n) + ",\"iccp_bytes\":" + str(iccp_n) + ",\"xmp_bytes\":" + str(xmp_n) + "}")
    else:
        println("File:       " + path)
        println("Format:     " + str_to_upper(fmt))
        println("Dimensions: " + str(im.width) + " x " + str(im.height))
        println("Alpha:      " + (if im.has_alpha != 0: "yes" else: "no"))
        println("File size:  " + str(fsize) + " bytes")
        println("Metadata:   EXIF=" + str(exif_n) + " B, ICC=" + str(iccp_n) + " B, XMP=" + str(xmp_n) + " B")
    return 0

fn make_out_path(in_path: string, root_in: string, opt: ImgOptions, suffix: string, new_ext: string) -> string:
    if opt.out_path != "" and fs_is_dir(root_in) == 0:
        return opt.out_path
    stem := p_stem(in_path)
    ext := if new_ext != "": new_ext else: p_extname(in_path)
    fname := stem + suffix + ext
    if opt.out_dir != "":
        if fs_is_dir(root_in) == 1:
            rel := p_relative(in_path, root_in)
            reld := p_dirname(rel)
            if reld != "" and reld != ".":
                return p_join(p_join(opt.out_dir, reld), fname)
        return p_join(opt.out_dir, fname)
    d := p_dirname(in_path)
    return if d == "" or d == ".": fname else: p_join(d, fname)

fn apply_transforms(im_in: RawImage, opt: ImgOptions, wm_img: RawImage) -> RawImage:
    mut im := im_in
    if opt.strip_meta:
        im.exif_bytes = ""
        im.xmp_bytes = ""
    if opt.crop_x >= 0 and opt.crop_y >= 0 and opt.crop_w > 0 and opt.crop_h > 0:
        im = img_crop(im, opt.crop_x, opt.crop_y, opt.crop_w, opt.crop_h)
    if opt.width > 0 or opt.height > 0:
        im = img_resize_fit(im, opt.width, opt.height, opt.fit, opt.gravity, opt.allow_upscale)
    if wm_img.ok == 1:
        im = img_watermark_image(im, wm_img, opt.wm_pos, opt.wm_opacity, opt.wm_scale, opt.wm_margin)
    if opt.wm_text != "":
        im = img_watermark_text(im, opt.wm_text, opt.wm_pos, opt.wm_opacity, opt.wm_text_scale, opt.wm_margin, opt.wm_r, opt.wm_g, opt.wm_b, opt.wm_pill)
    return im

fn process_responsive_file(in_path: string, root_in: string, opt: ImgOptions, wm_img: RawImage) -> int:
    mut base := decode_raster_file(in_path)
    if base.ok == 0:
        println("Error decoding " + in_path + ": " + base.err)
        return 1
    if opt.strip_meta:
        base.exif_bytes = ""
        base.xmp_bytes = ""
    if opt.crop_x >= 0 and opt.crop_y >= 0 and opt.crop_w > 0 and opt.crop_h > 0:
        base = img_crop(base, opt.crop_x, opt.crop_y, opt.crop_w, opt.crop_h)

    fmt := resolve_target_format(opt.format, in_path)
    ext := "." + fmt
    mut srcset := ""
    mut emitted := 0
    mut wi := 0
    nw := list_size(opt.responsive_widths)
    while wi < nw:
        tw := opt.responsive_widths[wi]
        if opt.allow_upscale or tw <= base.width:
            mut variant := img_clone(base)
            dh := (base.height * tw + base.width / 2) / base.width
            variant = img_resize_exact(variant, tw, if dh < 1: 1 else: dh)
            if wm_img.ok == 1:
                variant = img_watermark_image(variant, wm_img, opt.wm_pos, opt.wm_opacity, opt.wm_scale, opt.wm_margin)
            if opt.wm_text != "":
                variant = img_watermark_text(variant, opt.wm_text, opt.wm_pos, opt.wm_opacity, opt.wm_text_scale, opt.wm_margin, opt.wm_r, opt.wm_g, opt.wm_b, opt.wm_pill)
            out_p := make_out_path(in_path, root_in, opt, "-" + str(tw) + "w", ext)
            ensure_parent_dir(out_p)
            rc := encode_raster_file(variant, out_p, fmt, opt.quality, opt.method, opt.lossless)
            if variant.rgba != null:
                mem_free(variant.rgba)
            if rc != 0:
                println("Error writing " + out_p)
                if base.rgba != null:
                    mem_free(base.rgba)
                return 1
            if not opt.quiet:
                println("  [OK] " + out_p + " (" + str(tw) + "x" + str(dh) + ", " + str(p_file_size(out_p)) + " B)")
            if srcset != "":
                srcset = srcset + ", "
            srcset = srcset + p_basename(out_p) + " " + str(tw) + "w"
            emitted += 1
        wi += 1

    // If image was smaller than all requested breakpoints, emit original-width variant
    if emitted == 0:
        mut variant := img_clone(base)
        if wm_img.ok == 1:
            variant = img_watermark_image(variant, wm_img, opt.wm_pos, opt.wm_opacity, opt.wm_scale, opt.wm_margin)
        if opt.wm_text != "":
            variant = img_watermark_text(variant, opt.wm_text, opt.wm_pos, opt.wm_opacity, opt.wm_text_scale, opt.wm_margin, opt.wm_r, opt.wm_g, opt.wm_b, opt.wm_pill)
        out_p := make_out_path(in_path, root_in, opt, "-" + str(base.width) + "w", ext)
        ensure_parent_dir(out_p)
        rc := encode_raster_file(variant, out_p, fmt, opt.quality, opt.method, opt.lossless)
        if variant.rgba != null:
            mem_free(variant.rgba)
        if rc != 0:
            if base.rgba != null:
                mem_free(base.rgba)
            return 1
        srcset = p_basename(out_p) + " " + str(base.width) + "w"
        if not opt.quiet:
            println("  [OK] " + out_p + " (" + str(base.width) + "x" + str(base.height) + ", " + str(p_file_size(out_p)) + " B)")

    if opt.emit_html:
        println("  HTML: <img src=\"" + p_basename(make_out_path(in_path, root_in, opt, "-" + str(base.width) + "w", ext)) + "\" srcset=\"" + srcset + "\" sizes=\"(max-width: 768px) 100vw, 50vw\" loading=\"lazy\" decoding=\"async\" alt=\"\">")
    if base.rgba != null:
        mem_free(base.rgba)
    return 0

fn process_single_file(in_path: string, root_in: string, opt: ImgOptions, wm_img: RawImage) -> int:
    ext := p_lower_ext(in_path)
    if opt.mode == "svg-min" or (ext == ".svg" and opt.mode == "convert"):
        suf := if opt.out_path == "" and opt.out_dir == "": ".min" else: ""
        out_p := make_out_path(in_path, root_in, opt, suf, ".svg")
        ensure_parent_dir(out_p)
        sr := svg_minify_file(in_path, out_p)
        if not sr.ok:
            println("Error minifying SVG " + in_path + ": " + sr.err)
            return 1
        saved := sr.bytes_in - sr.bytes_out
        pct := if sr.bytes_in > 0: (saved * 100) / sr.bytes_in else: 0
        if opt.json_out:
            println("{\"in\":\"" + in_path + "\",\"out\":\"" + out_p + "\",\"bytes_in\":" + str(sr.bytes_in) + ",\"bytes_out\":" + str(sr.bytes_out) + ",\"saved_pct\":" + str(pct) + "}")
        elif not opt.quiet:
            println("[OK] " + in_path + " -> " + out_p + " (" + str(sr.bytes_in) + " -> " + str(sr.bytes_out) + " B, -" + str(pct) + "%)")
        return 0

    if opt.mode == "strip":
        suf := if opt.out_path == "" and opt.out_dir == "": ".stripped" else: ""
        out_p := make_out_path(in_path, root_in, opt, suf, "")
        ensure_parent_dir(out_p)
        mr := strip_metadata_file(in_path, out_p)
        if not mr.ok:
            println("Error stripping " + in_path + ": " + mr.err)
            return 1
        if opt.json_out:
            println("{\"in\":\"" + in_path + "\",\"out\":\"" + out_p + "\",\"bytes_in\":" + str(mr.bytes_in) + ",\"bytes_out\":" + str(mr.bytes_out) + ",\"stripped_chunks\":" + str(mr.stripped_chunks) + "}")
        elif not opt.quiet:
            println("[OK] " + in_path + " -> " + out_p + " (stripped " + str(mr.stripped_chunks) + " metadata chunks, " + str(mr.bytes_in) + " -> " + str(mr.bytes_out) + " B)")
        return 0

    if opt.mode == "responsive":
        if not opt.quiet:
            println("Responsive set for " + in_path + ":")
        return process_responsive_file(in_path, root_in, opt, wm_img)

    // Standard convert/transform pipeline
    mut im := decode_raster_file(in_path)
    if im.ok == 0:
        println("Error decoding " + in_path + ": " + im.err)
        return 1
    in_bytes := p_file_size(in_path)
    im = apply_transforms(im, opt, wm_img)
    fmt := resolve_target_format(opt.format, in_path)
    out_p := make_out_path(in_path, root_in, opt, "", "." + fmt)
    ensure_parent_dir(out_p)
    rc := encode_raster_file(im, out_p, fmt, opt.quality, opt.method, opt.lossless)
    out_w := im.width
    out_h := im.height
    if im.rgba != null:
        mem_free(im.rgba)
    if rc != 0:
        println("Error encoding " + out_p)
        return 1
    out_bytes := p_file_size(out_p)
    if opt.json_out:
        println("{\"in\":\"" + in_path + "\",\"out\":\"" + out_p + "\",\"width\":" + str(out_w) + ",\"height\":" + str(out_h) + ",\"bytes_in\":" + str(in_bytes) + ",\"bytes_out\":" + str(out_bytes) + "}")
    elif not opt.quiet:
        println("[OK] " + in_path + " -> " + out_p + " (" + str(out_w) + "x" + str(out_h) + ", " + str(in_bytes) + " -> " + str(out_bytes) + " B)")
    return 0

fn run_pipeline(opt: ImgOptions) -> int:
    if opt.mode == "inspect":
        return run_inspect(opt.input_path, opt.json_out)

    mut wm_img := img_fail("none")
    if opt.wm_image != "":
        wm_img = decode_raster_file(opt.wm_image)
        if wm_img.ok == 0:
            println("Error loading watermark image " + opt.wm_image + ": " + wm_img.err)
            return 1

    rec_i := if opt.recursive: 1 else: 0
    files := im_collect_images(opt.input_path, opt.out_dir, rec_i)
    if list_size(files) == 0:
        println("No supported image files found at: " + opt.input_path)
        if wm_img.rgba != null:
            mem_free(wm_img.rgba)
        return 1

    mut failed := 0
    mut i := 0
    while i < list_size(files):
        rc := process_single_file(files[i], opt.input_path, opt, wm_img)
        if rc != 0:
            failed += 1
        i += 1

    if wm_img.rgba != null:
        mem_free(wm_img.rgba)
    return if failed > 0: 1 else: 0
