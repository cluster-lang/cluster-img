// Pure-Cluster lossless EXIF/XMP/comment metadata stripper for JPEG, PNG, and WebP.

import src.binbuf
import src.image

model StripResult:
    ok: bool
    bytes_in: int
    bytes_out: int
    stripped_chunks: int
    err: string

fn strip_jpeg_bytes(data: string) -> (BinBuf, int):
    n := string_length(data)
    mut out := bin_new(n)
    mut stripped := 0
    if n < 4 or byte_at(data, 0) != 255 or byte_at(data, 1) != 216:
        return (out, -1)
    bin_push(&out, 255)
    bin_push(&out, 216)

    mut pos := 2
    while pos < n:
        b := byte_at(data, pos)
        if b != 255:
            // Copy remaining scan data verbatim
            while pos < n:
                bin_push(&out, byte_at(data, pos))
                pos += 1
            break
        while pos < n and byte_at(data, pos) == 255:
            pos += 1
        if pos >= n:
            break
        marker := byte_at(data, pos)
        pos += 1
        if marker == 0:
            bin_push(&out, 255)
            bin_push(&out, 0)
            continue
        if marker == 217:
            // EOI
            bin_push(&out, 255)
            bin_push(&out, 217)
            break
        if marker >= 208 and marker <= 215:
            // RST0..RST7
            bin_push(&out, 255)
            bin_push(&out, marker)
            continue
        if marker == 218:
            // SOS: emit marker + header + rest of entropy stream
            bin_push(&out, 255)
            bin_push(&out, 218)
            while pos < n:
                bin_push(&out, byte_at(data, pos))
                pos += 1
            break
        if pos + 1 >= n:
            break
        seg_len := img_u16be(data, pos)
        if seg_len < 2 or pos + seg_len > n:
            break
        // Strip APP1..APP15 (225..239) and COM (254); keep APP0 (224) JFIF
        is_meta := (marker >= 225 and marker <= 239) or marker == 254
        if is_meta:
            stripped += 1
        else:
            bin_push(&out, 255)
            bin_push(&out, marker)
            mut k := 0
            while k < seg_len:
                bin_push(&out, byte_at(data, pos + k))
                k += 1
        pos += seg_len
    return (out, stripped)

fn strip_png_bytes(data: string) -> (BinBuf, int):
    n := string_length(data)
    mut out := bin_new(n)
    mut stripped := 0
    if n < 8 or byte_at(data, 0) != 137 or byte_at(data, 1) != 80 or byte_at(data, 2) != 78 or byte_at(data, 3) != 71:
        return (out, -1)
    mut i := 0
    while i < 8:
        bin_push(&out, byte_at(data, i))
        i += 1
    mut pos := 8
    while pos + 12 <= n:
        clen := img_u32be(data, pos)
        tag := img_tag4(data, pos + 4)
        total := 12 + clen
        if clen < 0 or pos + total > n:
            break
        is_meta := (tag == "eXIf" or tag == "tEXt" or tag == "zTXt" or tag == "iTXt" or tag == "tIME")
        if is_meta:
            stripped += 1
        else:
            mut k := 0
            while k < total:
                bin_push(&out, byte_at(data, pos + k))
                k += 1
        pos += total
        if tag == "IEND":
            break
    return (out, stripped)

fn strip_webp_bytes(data: string) -> (BinBuf, int):
    n := string_length(data)
    mut out := bin_new(n)
    mut stripped := 0
    if n < 12 or img_tag4(data, 0) != "RIFF" or img_tag4(data, 8) != "WEBP":
        return (out, -1)
    bin_push_str(&out, "RIFF")
    bin_push_u32le(&out, 0)
    bin_push_str(&out, "WEBP")

    mut pos := 12
    mut vp8x_off := -1
    while pos + 8 <= n:
        tag := img_tag4(data, pos)
        clen := img_u32le(data, pos + 4)
        padded := clen + (clen & 1)
        if clen < 0 or pos + 8 + padded > n:
            break
        if tag == "EXIF" or tag == "XMP ":
            stripped += 1
        else:
            if tag == "VP8X":
                vp8x_off = out.len
            mut k := 0
            while k < 8 + padded:
                bin_push(&out, byte_at(data, pos + k))
                k += 1
        pos += 8 + padded

    // Clear EXIF (bit 3 = 8) and XMP (bit 2 = 4) flags in VP8X if present
    if vp8x_off >= 0 and vp8x_off + 9 < out.len:
        flags := ptr_read_u8(ptr_add(out.data, vp8x_off + 8)) & 255
        ptr_write_u8(ptr_add(out.data, vp8x_off + 8), flags & (255 - 12))

    // Patch RIFF size at offset 4
    riff_sz := out.len - 8
    ptr_write_u8(ptr_add(out.data, 4), riff_sz & 255)
    ptr_write_u8(ptr_add(out.data, 5), (riff_sz >> 8) & 255)
    ptr_write_u8(ptr_add(out.data, 6), (riff_sz >> 16) & 255)
    ptr_write_u8(ptr_add(out.data, 7), (riff_sz >> 24) & 255)
    return (out, stripped)

fn strip_metadata_file(in_path: string, out_path: string) -> StripResult:
    data := img_read_file(in_path)
    n := string_length(data)
    if n < 12:
        return StripResult(ok: false, bytes_in: n, bytes_out: 0, stripped_chunks: 0, err: "unreadable file")

    b0 := byte_at(data, 0)
    b1 := byte_at(data, 1)
    mut out := bin_new(0)
    mut cnt := -1
    if b0 == 255 and b1 == 216:
        (out, cnt) = strip_jpeg_bytes(data)
    elif b0 == 137 and b1 == 80 and byte_at(data, 2) == 78 and byte_at(data, 3) == 71:
        (out, cnt) = strip_png_bytes(data)
    elif img_tag4(data, 0) == "RIFF" and img_tag4(data, 8) == "WEBP":
        (out, cnt) = strip_webp_bytes(data)
    else:
        bin_free(&out)
        return StripResult(ok: false, bytes_in: n, bytes_out: 0, stripped_chunks: 0, err: "lossless strip supports JPEG, PNG, and WebP")

    if cnt < 0:
        bin_free(&out)
        return StripResult(ok: false, bytes_in: n, bytes_out: 0, stripped_chunks: 0, err: "invalid container headers")

    ok := bin_write_file(out, out_path)
    olen := out.len
    bin_free(&out)
    if not ok:
        return StripResult(ok: false, bytes_in: n, bytes_out: 0, stripped_chunks: cnt, err: "failed to write output")
    return StripResult(ok: true, bytes_in: n, bytes_out: olen, stripped_chunks: cnt, err: "")
