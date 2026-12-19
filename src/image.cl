// Common decoded-image container and byte helpers for pure-Cluster decoders.

import "std/sysutil.cl"
import "src/paths.cl"

model RawImage:
    ok: int := 0
    width: int := 0
    height: int := 0
    has_alpha: int := 0
    rgba: ptr := null
    err: string := ""
    exif_bytes: string := ""
    iccp_bytes: string := ""
    xmp_bytes: string := ""

fn img_fail(msg: string) -> RawImage:
    r := RawImage()
    r.ok = 0
    r.err = msg
    return r

fn img_read_file(path: string) -> string:
    fd := sys_posix_open_ro(path)
    if fd < 0:
        return ""
    cap := 65536
    buf := mem_alloc(cap)
    total := 0
    done := 0
    while done == 0:
        if total >= cap:
            nb := mem_alloc(cap * 2)
            i := 0
            while i < total:
                ptr_write_u8(ptr_add(nb, i), ptr_read_u8(ptr_add(buf, i)))
                i = i + 1
            cap = cap * 2
            buf = nb
        n := sys_posix_read(fd, ptr_add(buf, total), cap - total)
        if n <= 0:
            done = 1
        else:
            total = total + n
    sys_posix_close(fd)
    if total == 0:
        return ""
    return str_from_parts(buf, total)

fn img_u16be(s: string, o: int) -> int:
    n := string_length(s)
    if o < 0 or o + 1 >= n:
        return 0
    return byte_at(s, o) * 256 + byte_at(s, o + 1)

fn img_u32be(s: string, o: int) -> int:
    n := string_length(s)
    if o < 0 or o + 3 >= n:
        return 0
    return byte_at(s, o) * 16777216 + byte_at(s, o + 1) * 65536 + byte_at(s, o + 2) * 256 + byte_at(s, o + 3)

fn img_u16le(s: string, o: int) -> int:
    n := string_length(s)
    if o < 0 or o + 1 >= n:
        return 0
    return byte_at(s, o) + byte_at(s, o + 1) * 256

fn img_u32le(s: string, o: int) -> int:
    n := string_length(s)
    if o < 0 or o + 3 >= n:
        return 0
    return byte_at(s, o) + byte_at(s, o + 1) * 256 + byte_at(s, o + 2) * 65536 + byte_at(s, o + 3) * 16777216

fn img_i32le(s: string, o: int) -> int:
    v := img_u32le(s, o)
    if v >= 2147483648:
        return v - 4294967296
    return v

fn img_tag4(s: string, o: int) -> string:
    if o < 0 or o + 4 > string_length(s):
        return ""
    a := byte_at(s, o)
    b := byte_at(s, o + 1)
    c := byte_at(s, o + 2)
    d := byte_at(s, o + 3)
    return chr(a) + chr(b) + chr(c) + chr(d)

fn img_px(rgba: ptr, idx: int, r: int, g: int, b: int, a: int):
    o := idx * 4
    ptr_write_u8(ptr_add(rgba, o), r)
    ptr_write_u8(ptr_add(rgba, o + 1), g)
    ptr_write_u8(ptr_add(rgba, o + 2), b)
    ptr_write_u8(ptr_add(rgba, o + 3), a)

fn img_clamp8(v: int) -> int:
    if v < 0:
        return 0
    if v > 255:
        return 255
    return v

fn img_apply_orientation(img: RawImage, orient: int) -> RawImage:
    if img.ok == 0 or orient <= 1 or orient > 8:
        return img
    w := img.width
    h := img.height
    nw := w
    nh := h
    if orient >= 5:
        nw = h
        nh = w
    dst := mem_alloc(nw * nh * 4)
    dy := 0
    while dy < nh:
        dx := 0
        while dx < nw:
            sx := dx
            sy := dy
            if orient == 2:
                sx = w - 1 - dx
            elif orient == 3:
                sx = w - 1 - dx
                sy = h - 1 - dy
            elif orient == 4:
                sy = h - 1 - dy
            elif orient == 5:
                sx = dy
                sy = dx
            elif orient == 6:
                sx = dy
                sy = h - 1 - dx
            elif orient == 7:
                sx = w - 1 - dy
                sy = h - 1 - dx
            elif orient == 8:
                sx = w - 1 - dy
                sy = dx
            so := (sy * w + sx) * 4
            do := (dy * nw + dx) * 4
            ptr_write_u8(ptr_add(dst, do), ptr_read_u8(ptr_add(img.rgba, so)))
            ptr_write_u8(ptr_add(dst, do + 1), ptr_read_u8(ptr_add(img.rgba, so + 1)))
            ptr_write_u8(ptr_add(dst, do + 2), ptr_read_u8(ptr_add(img.rgba, so + 2)))
            ptr_write_u8(ptr_add(dst, do + 3), ptr_read_u8(ptr_add(img.rgba, so + 3)))
            dx = dx + 1
        dy = dy + 1
    mem_free(img.rgba)
    res := img
    res.width = nw
    res.height = nh
    res.rgba = dst
    return res
