// Pure-Cluster TIFF decoder (II/MM uncompressed 8-bit RGB, RGBA, Grayscale).

import "src/image.cl"

fn tiff_u16(data: string, o: int, le: int) -> int:
    if le == 1:
        return img_u16le(data, o)
    return img_u16be(data, o)

fn tiff_u32(data: string, o: int, le: int) -> int:
    if le == 1:
        return img_u32le(data, o)
    return img_u32be(data, o)

fn tiff_tag_val(data: string, ent: int, le: int) -> int:
    typ := tiff_u16(data, ent + 2, le)
    cnt := tiff_u32(data, ent + 4, le)
    if cnt == 1 and typ == 3:
        return tiff_u16(data, ent + 8, le)
    return tiff_u32(data, ent + 8, le)

fn tiff_read_arr(data: string, ent: int, le: int, &out: vector[int]):
    typ := tiff_u16(data, ent + 2, le)
    cnt := tiff_u32(data, ent + 4, le)
    val_off := tiff_u32(data, ent + 8, le)
    elem_sz := 4
    if typ == 3:
        elem_sz = 2
    elif typ == 1:
        elem_sz = 1
    if cnt * elem_sz <= 4:
        i := 0
        while i < cnt:
            if elem_sz == 2:
                list_push(out, tiff_u16(data, ent + 8 + i * 2, le))
            elif elem_sz == 1:
                list_push(out, byte_at(data, ent + 8 + i))
            else:
                list_push(out, tiff_u32(data, ent + 8 + i * 4, le))
            i = i + 1
    else:
        i := 0
        while i < cnt:
            if elem_sz == 2:
                list_push(out, tiff_u16(data, val_off + i * 2, le))
            elif elem_sz == 1:
                list_push(out, byte_at(data, val_off + i))
            else:
                list_push(out, tiff_u32(data, val_off + i * 4, le))
            i = i + 1

fn dec_tiff_bytes(data: string) -> RawImage:
    n := string_length(data)
    if n < 16:
        return img_fail("tiff too short")
    b0 := byte_at(data, 0)
    b1 := byte_at(data, 1)
    le := 1
    if b0 == 73 and b1 == 73:
        le = 1
    elif b0 == 77 and b1 == 77:
        le = 0
    else:
        return img_fail("not a tiff")
    if tiff_u16(data, 2, le) != 42:
        return img_fail("invalid tiff magic")
    ifd := tiff_u32(data, 4, le)
    if ifd <= 0 or ifd + 2 > n:
        return img_fail("invalid tiff ifd")
    num_ent := tiff_u16(data, ifd, le)
    w := 0
    h := 0
    comp := 1
    spp := 3
    rps := 0
    bps := 8
    orient := 1
    bps_arr := vector[int]()
    strip_offs := vector[int]()
    strip_bytes := vector[int]()
    ei := 0
    while ei < num_ent:
        ent := ifd + 2 + ei * 12
        if ent + 12 > n:
            break
        tag := tiff_u16(data, ent, le)
        if tag == 256:
            w = tiff_tag_val(data, ent, le)
        elif tag == 257:
            h = tiff_tag_val(data, ent, le)
        elif tag == 258:
            tiff_read_arr(data, ent, le, bps_arr)
            if list_size(bps_arr) > 0:
                bps = bps_arr[(0)]
        elif tag == 259:
            comp = tiff_tag_val(data, ent, le)
        elif tag == 273:
            tiff_read_arr(data, ent, le, strip_offs)
        elif tag == 274:
            orient = tiff_tag_val(data, ent, le)
        elif tag == 277:
            spp = tiff_tag_val(data, ent, le)
        elif tag == 278:
            rps = tiff_tag_val(data, ent, le)
        elif tag == 279:
            tiff_read_arr(data, ent, le, strip_bytes)
        ei = ei + 1
    if w <= 0 or h <= 0 or list_size(strip_offs) == 0:
        return img_fail("invalid tiff headers")
    if comp != 1:
        return img_fail("unsupported tiff compression")
    if rps <= 0:
        rps = h
    rgba := mem_alloc(w * h * 4)
    has_a := 0
    if spp >= 4:
        has_a = 1
    bpc := 1
    if bps == 16:
        bpc = 2
    y := 0
    si := 0
    while y < h and si < list_size(strip_offs):
        soff := strip_offs[(si)]
        rows_in_strip := rps
        if y + rows_in_strip > h:
            rows_in_strip = h - y
        sy := 0
        while sy < rows_in_strip:
            x := 0
            while x < w:
                po := soff + (sy * w + x) * spp * bpc
                if po + spp * bpc <= n:
                    if bpc == 2:
                        if spp == 1:
                            v := tiff_u16(data, po, le) >> 8
                            img_px(rgba, (y + sy) * w + x, v, v, v, 255)
                        elif spp == 3:
                            img_px(rgba, (y + sy) * w + x, tiff_u16(data, po, le) >> 8, tiff_u16(data, po + 2, le) >> 8, tiff_u16(data, po + 4, le) >> 8, 255)
                        else:
                            img_px(rgba, (y + sy) * w + x, tiff_u16(data, po, le) >> 8, tiff_u16(data, po + 2, le) >> 8, tiff_u16(data, po + 4, le) >> 8, tiff_u16(data, po + 6, le) >> 8)
                    else:
                        if spp == 1:
                            v := byte_at(data, po)
                            img_px(rgba, (y + sy) * w + x, v, v, v, 255)
                        elif spp == 3:
                            img_px(rgba, (y + sy) * w + x, byte_at(data, po), byte_at(data, po + 1), byte_at(data, po + 2), 255)
                        else:
                            img_px(rgba, (y + sy) * w + x, byte_at(data, po), byte_at(data, po + 1), byte_at(data, po + 2), byte_at(data, po + 3))
                x = x + 1
            sy = sy + 1
        y = y + rows_in_strip
        si = si + 1
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = has_a
    res.rgba = rgba
    if orient > 1 and orient <= 8:
        return img_apply_orientation(res, orient)
    return res
