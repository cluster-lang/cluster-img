// Pure-Cluster BMP decoder (24-bit and 32-bit uncompressed BI_RGB).

import "src/image.cl"

fn dec_bmp_bytes(data: string) -> RawImage:
    n := string_length(data)
    if n < 54:
        return img_fail("bmp too short")
    if byte_at(data, 0) != 66 or byte_at(data, 1) != 77:
        return img_fail("not a bmp")
    pix_off := img_u32le(data, 10)
    w := img_i32le(data, 18)
    raw_h := img_i32le(data, 22)
    bpp := img_u16le(data, 28)
    comp := img_u32le(data, 30)
    top_down := 0
    h := raw_h
    if h < 0:
        h = -h
        top_down = 1
    if w <= 0 or h <= 0:
        return img_fail("invalid bmp dimensions")
    if comp != 0 and comp != 3:
        return img_fail("unsupported bmp compression")
    if bpp != 24 and bpp != 32:
        return img_fail("unsupported bmp bpp")
    row_bytes := w * (bpp / 8)
    row_stride := (row_bytes + 3) & -4
    if pix_off + row_stride * h > n:
        return img_fail("bmp truncated")
    rgba := mem_alloc(w * h * 4)
    has_a := 0
    if bpp == 32:
        has_a = 1
    y := 0
    while y < h:
        src_y := h - 1 - y
        if top_down == 1:
            src_y = y
        ro := pix_off + src_y * row_stride
        x := 0
        while x < w:
            if bpp == 24:
                o := ro + x * 3
                b := byte_at(data, o)
                g := byte_at(data, o + 1)
                r := byte_at(data, o + 2)
                img_px(rgba, y * w + x, r, g, b, 255)
            else:
                o := ro + x * 4
                b := byte_at(data, o)
                g := byte_at(data, o + 1)
                r := byte_at(data, o + 2)
                a := byte_at(data, o + 3)
                img_px(rgba, y * w + x, r, g, b, a)
            x = x + 1
        y = y + 1
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = has_a
    res.rgba = rgba
    return res
