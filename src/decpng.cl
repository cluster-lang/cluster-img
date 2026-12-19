// Pure-Cluster PNG decoder, emits RGBA.

import "std/sysutil.cl"
import "src/image.cl"
import "src/inflate.cl"

fn png_paeth(a: int, b: int, c: int) -> int:
    p := a + b - c
    pa := p - a
    if pa < 0:
        pa = -pa
    pb := p - b
    if pb < 0:
        pb = -pb
    pc := p - c
    if pc < 0:
        pc = -pc
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

fn png_unfilter(raw: ptr, rowoff: int, prev: int, rowbytes: int, bpp: int, ftype: int):
    if ftype == 0:
        return
    x := 0
    while x < rowbytes:
        v := ptr_read_u8(ptr_add(raw, rowoff + x))
        a := 0
        if x >= bpp:
            a = ptr_read_u8(ptr_add(raw, rowoff + x - bpp))
        b := 0
        if prev >= 0:
            b = ptr_read_u8(ptr_add(raw, prev + x))
        c := 0
        if prev >= 0 and x >= bpp:
            c = ptr_read_u8(ptr_add(raw, prev + x - bpp))
        add := 0
        if ftype == 1:
            add = a
        elif ftype == 2:
            add = b
        elif ftype == 3:
            add = (a + b) / 2
        elif ftype == 4:
            add = png_paeth(a, b, c)
        ptr_write_u8(ptr_add(raw, rowoff + x), (v + add) & 255)
        x = x + 1

fn png_trns_u16(trns: string, o: int) -> int:
    return byte_at(trns, o) * 256 + byte_at(trns, o + 1)

fn png_sample(raw: ptr, rowoff: int, i: int, bitdepth: int, chans: int, ch: int) -> int:
    // returns raw sample value at pixel i, channel ch
    if bitdepth == 8:
        return ptr_read_u8(ptr_add(raw, rowoff + i * chans + ch))
    if bitdepth == 16:
        o := rowoff + (i * chans + ch) * 2
        return ptr_read_u8(ptr_add(raw, o)) * 256 + ptr_read_u8(ptr_add(raw, o + 1))
    per := 8 / bitdepth
    bitpos := i * bitdepth
    bo := rowoff + bitpos / 8
    shift := 8 - bitdepth - (bitpos % 8)
    return (ptr_read_u8(ptr_add(raw, bo)) >> shift) & ((1 << bitdepth) - 1)

fn png_to8(s: int, bitdepth: int) -> int:
    if bitdepth == 8:
        return s
    if bitdepth == 16:
        return s / 256
    return s * 255 / ((1 << bitdepth) - 1)

fn png_write_pixel(rgba: ptr, px_idx: int, raw: ptr, rowoff: int, col: int, ctype: int, bdepth: int, &plte: string, &trns: string):
    r := 0
    g := 0
    b := 0
    a := 255
    if ctype == 0:
        v := png_to8(png_sample(raw, rowoff, col, bdepth, 1, 0), bdepth)
        r = v
        g = v
        b = v
        if string_length(trns) >= 2:
            raw_v := png_sample(raw, rowoff, col, bdepth, 1, 0)
            if raw_v == png_trns_u16(trns, 0):
                a = 0
    elif ctype == 2:
        r = png_to8(png_sample(raw, rowoff, col, bdepth, 3, 0), bdepth)
        g = png_to8(png_sample(raw, rowoff, col, bdepth, 3, 1), bdepth)
        b = png_to8(png_sample(raw, rowoff, col, bdepth, 3, 2), bdepth)
        if string_length(trns) >= 6:
            rr := png_sample(raw, rowoff, col, bdepth, 3, 0)
            gg := png_sample(raw, rowoff, col, bdepth, 3, 1)
            bb := png_sample(raw, rowoff, col, bdepth, 3, 2)
            if rr == png_trns_u16(trns, 0) and gg == png_trns_u16(trns, 2) and bb == png_trns_u16(trns, 4):
                a = 0
    elif ctype == 3:
        idx := png_sample(raw, rowoff, col, bdepth, 1, 0)
        if idx * 3 + 2 < string_length(plte):
            r = byte_at(plte, idx * 3)
            g = byte_at(plte, idx * 3 + 1)
            b = byte_at(plte, idx * 3 + 2)
        if idx < string_length(trns):
            a = byte_at(trns, idx)
    elif ctype == 4:
        v := png_to8(png_sample(raw, rowoff, col, bdepth, 2, 0), bdepth)
        a = png_to8(png_sample(raw, rowoff, col, bdepth, 2, 1), bdepth)
        r = v
        g = v
        b = v
    elif ctype == 6:
        r = png_to8(png_sample(raw, rowoff, col, bdepth, 4, 0), bdepth)
        g = png_to8(png_sample(raw, rowoff, col, bdepth, 4, 1), bdepth)
        b = png_to8(png_sample(raw, rowoff, col, bdepth, 4, 2), bdepth)
        a = png_to8(png_sample(raw, rowoff, col, bdepth, 4, 3), bdepth)
    img_px(rgba, px_idx, r, g, b, a)

fn png_chans(ctype: int) -> int:
    if ctype == 0:
        return 1
    if ctype == 2:
        return 3
    if ctype == 3:
        return 1
    if ctype == 4:
        return 2
    if ctype == 6:
        return 4
    return 0

fn dec_png_bytes(data: string) -> RawImage:
    n := string_length(data)
    if n < 33:
        return img_fail("png too short")
    if byte_at(data, 0) != 137 or byte_at(data, 1) != 80 or byte_at(data, 2) != 78 or byte_at(data, 3) != 71:
        return img_fail("not a png")
    w := 0
    h := 0
    bdepth := 0
    ctype := 0
    interlace := 0
    plte := ""
    trns := ""
    idat_parts := vector[string]()
    idat_len := 0
    pos := 8
    while pos + 12 <= n:
        clen := img_u32be(data, pos)
        tag := img_tag4(data, pos + 4)
        dstart := pos + 8
        if dstart + clen + 4 > n:
            break
        if tag == "IHDR" and clen >= 13:
            w = img_u32be(data, dstart)
            h = img_u32be(data, dstart + 4)
            bdepth = byte_at(data, dstart + 8)
            ctype = byte_at(data, dstart + 9)
            interlace = byte_at(data, dstart + 12)
        elif tag == "PLTE":
            plte = ins_slice(data, dstart, dstart + clen)
        elif tag == "tRNS":
            trns = ins_slice(data, dstart, dstart + clen)
        elif tag == "IDAT":
            list_push(idat_parts, ins_slice(data, dstart, dstart + clen))
            idat_len = idat_len + clen
        elif tag == "IEND":
            break
        pos = dstart + clen + 4
    if w <= 0 or h <= 0 or idat_len <= 0:
        return img_fail("invalid png headers")
    chans := png_chans(ctype)
    if chans == 0:
        return img_fail("unsupported png color type")
    zbuf := mem_alloc(idat_len)
    zoff := 0
    pi := 0
    while pi < list_size(idat_parts):
        part := idat_parts[(pi)]
        plen := string_length(part)
        j := 0
        while j < plen:
            ptr_write_u8(ptr_add(zbuf, zoff + j), byte_at(part, j))
            j = j + 1
        zoff = zoff + plen
        pi = pi + 1
    zstr := str_from_parts(zbuf, idat_len)
    mem_free(zbuf)
    bpp := (chans * bdepth + 7) / 8
    raw_cap := h * ((w * chans * bdepth + 7) / 8 + 1) + 64
    raw := mem_alloc(raw_cap)
    inf_n := inflate_zlib(zstr, 0, idat_len, raw, raw_cap)
    if inf_n < 0:
        mem_free(raw)
        return img_fail("png inflate failed")
    rgba := mem_alloc(w * h * 4)
    has_a := 0
    if ctype == 4 or ctype == 6 or string_length(trns) > 0:
        has_a = 1
    if interlace == 0:
        rowbytes := (w * chans * bdepth + 7) / 8
        stride := rowbytes + 1
        y := 0
        while y < h:
            ro := y * stride
            ftype := ptr_read_u8(ptr_add(raw, ro))
            prev := -1
            if y > 0:
                prev = (y - 1) * stride + 1
            png_unfilter(raw, ro + 1, prev, rowbytes, bpp, ftype)
            x := 0
            while x < w:
                png_write_pixel(rgba, y * w + x, raw, ro + 1, x, ctype, bdepth, plte, trns)
                x = x + 1
            y = y + 1
    else:
        x0s := [0, 4, 0, 2, 0, 1, 0]
        y0s := [0, 0, 4, 0, 2, 0, 1]
        dxs := [8, 8, 4, 4, 2, 2, 1]
        dys := [8, 8, 8, 4, 4, 2, 2]
        ro := 0
        pass := 0
        while pass < 7:
            x0 := x0s[(pass)]
            y0 := y0s[(pass)]
            dx := dxs[(pass)]
            dy := dys[(pass)]
            pw := 0
            if w > x0:
                pw = (w - x0 + dx - 1) / dx
            ph := 0
            if h > y0:
                ph = (h - y0 + dy - 1) / dy
            if pw > 0 and ph > 0:
                rowbytes := (pw * chans * bdepth + 7) / 8
                stride := rowbytes + 1
                py := 0
                while py < ph:
                    ftype := ptr_read_u8(ptr_add(raw, ro))
                    prev := -1
                    if py > 0:
                        prev = ro - stride + 1
                    png_unfilter(raw, ro + 1, prev, rowbytes, bpp, ftype)
                    px := 0
                    while px < pw:
                        png_write_pixel(rgba, (y0 + py * dy) * w + (x0 + px * dx), raw, ro + 1, px, ctype, bdepth, plte, trns)
                        px = px + 1
                    ro = ro + stride
                    py = py + 1
            pass = pass + 1
    mem_free(raw)
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = has_a
    res.rgba = rgba
    return res
