// Pure-Cluster image and 5x7 bitmap-text watermarker with alpha compositing and tile/corner placement.

import src.binbuf
import src.image
import src.resize

fn wm_blend_pixel(base_rgba: ptr, idx: int, sr: int, sg: int, sb: int, sa: int):
    if sa <= 0:
        return
    o := idx * 4
    dr := ptr_read_u8(ptr_add(base_rgba, o)) & 255
    dg := ptr_read_u8(ptr_add(base_rgba, o + 1)) & 255
    db := ptr_read_u8(ptr_add(base_rgba, o + 2)) & 255
    da := ptr_read_u8(ptr_add(base_rgba, o + 3)) & 255
    inv := 255 - sa
    nr := (sr * sa + dr * inv + 127) / 255
    ng := (sg * sa + dg * inv + 127) / 255
    nb := (sb * sa + db * inv + 127) / 255
    na := sa + (da * inv + 127) / 255
    img_px(base_rgba, idx, img_clamp8(nr), img_clamp8(ng), img_clamp8(nb), img_clamp8(na))

fn wm_stamp_image(base: RawImage, wm: RawImage, ox: int, oy: int, opacity_pct: int):
    op := if opacity_pct < 0: 0 else: (if opacity_pct > 100: 100 else: opacity_pct)
    mut y := 0
    while y < wm.height:
        by := oy + y
        if by >= 0 and by < base.height:
            mut x := 0
            while x < wm.width:
                bx := ox + x
                if bx >= 0 and bx < base.width:
                    so := (y * wm.width + x) * 4
                    sr := ptr_read_u8(ptr_add(wm.rgba, so)) & 255
                    sg := ptr_read_u8(ptr_add(wm.rgba, so + 1)) & 255
                    sb := ptr_read_u8(ptr_add(wm.rgba, so + 2)) & 255
                    sa := ((ptr_read_u8(ptr_add(wm.rgba, so + 3)) & 255) * op + 50) / 100
                    wm_blend_pixel(base.rgba, by * base.width + bx, sr, sg, sb, sa)
                x += 1
        y += 1

fn wm_compute_pos(bw: int, bh: int, ww: int, wh: int, pos: string, margin: int) -> (int, int):
    mut x := bw - ww - margin
    mut y := bh - wh - margin
    if pos == "tl":
        x = margin
        y = margin
    elif pos == "tr":
        x = bw - ww - margin
        y = margin
    elif pos == "bl":
        x = margin
        y = bh - wh - margin
    elif pos == "center":
        x = (bw - ww) / 2
        y = (bh - wh) / 2
    if x < 0:
        x = 0
    if y < 0:
        y = 0
    return (x, y)

fn img_watermark_image(base: RawImage, wm_in: RawImage, pos: string, opacity_pct: int, scale_pct: int, margin: int) -> RawImage:
    if base.ok == 0 or wm_in.ok == 0:
        return base
    mut wm := img_clone(wm_in)
    if scale_pct > 0 and base.width > 0:
        target_w := (base.width * scale_pct + 50) / 100
        if target_w > 0 and target_w != wm.width:
            dh := (wm.height * target_w + wm.width / 2) / wm.width
            wm = img_resize_exact(wm, target_w, if dh < 1: 1 else: dh)

    if pos == "tile":
        step_x := wm.width + margin * 2
        step_y := wm.height + margin * 2
        mut ty := margin
        while ty < base.height:
            mut tx := margin
            while tx < base.width:
                wm_stamp_image(base, wm, tx, ty, opacity_pct)
                tx += if step_x > 16: step_x else: 16
            ty += if step_y > 16: step_y else: 16
    else:
        (ox, oy) := wm_compute_pos(base.width, base.height, wm.width, wm.height, pos, margin)
        wm_stamp_image(base, wm, ox, oy, opacity_pct)

    if wm.rgba != null:
        mem_free(wm.rgba)
    return base

// Compact 5x7 bitmap glyph rows (5 bits per row, MSB=leftmost, 7 rows)
fn wm_glyph_rows(ch: int) -> vector[int]:
    // Uppercase A-Z, digits 0-9, common symbols; lowercase maps to uppercase for crispness
    mut c := ch
    if c >= 97 and c <= 122:
        c -= 32
    if c == 65: return [14, 17, 17, 31, 17, 17, 17] // A
    if c == 66: return [30, 17, 17, 30, 17, 17, 30] // B
    if c == 67: return [14, 17, 16, 16, 16, 17, 14] // C
    if c == 68: return [28, 18, 17, 17, 17, 18, 28] // D
    if c == 69: return [31, 16, 16, 30, 16, 16, 31] // E
    if c == 70: return [31, 16, 16, 30, 16, 16, 16] // F
    if c == 71: return [14, 17, 16, 23, 17, 17, 15] // G
    if c == 72: return [17, 17, 17, 31, 17, 17, 17] // H
    if c == 73: return [14, 4, 4, 4, 4, 4, 14]     // I
    if c == 74: return [7, 2, 2, 2, 2, 18, 12]      // J
    if c == 75: return [17, 18, 20, 24, 20, 18, 17] // K
    if c == 76: return [16, 16, 16, 16, 16, 16, 31] // L
    if c == 77: return [17, 27, 21, 21, 17, 17, 17] // M
    if c == 78: return [17, 25, 21, 19, 17, 17, 17] // N
    if c == 79: return [14, 17, 17, 17, 17, 17, 14] // O
    if c == 80: return [30, 17, 17, 30, 16, 16, 16] // P
    if c == 81: return [14, 17, 17, 17, 21, 18, 13] // Q
    if c == 82: return [30, 17, 17, 30, 20, 18, 17] // R
    if c == 83: return [15, 16, 16, 14, 1, 1, 30]   // S
    if c == 84: return [31, 4, 4, 4, 4, 4, 4]       // T
    if c == 85: return [17, 17, 17, 17, 17, 17, 14] // U
    if c == 86: return [17, 17, 17, 17, 17, 10, 4]  // V
    if c == 87: return [17, 17, 17, 21, 21, 27, 17] // W
    if c == 88: return [17, 17, 10, 4, 10, 17, 17]  // X
    if c == 89: return [17, 17, 10, 4, 4, 4, 4]     // Y
    if c == 90: return [31, 1, 2, 4, 8, 16, 31]     // Z
    if c == 48: return [14, 17, 19, 21, 25, 17, 14] // 0
    if c == 49: return [4, 12, 4, 4, 4, 4, 14]      // 1
    if c == 50: return [14, 17, 1, 2, 4, 8, 31]     // 2
    if c == 51: return [30, 1, 1, 14, 1, 1, 30]     // 3
    if c == 52: return [2, 6, 10, 18, 31, 2, 2]     // 4
    if c == 53: return [31, 16, 30, 1, 1, 17, 14]   // 5
    if c == 54: return [6, 8, 16, 30, 17, 17, 14]   // 6
    if c == 55: return [31, 1, 2, 4, 8, 8, 8]       // 7
    if c == 56: return [14, 17, 17, 14, 17, 17, 14] // 8
    if c == 57: return [14, 17, 17, 15, 1, 2, 12]   // 9
    if c == 46: return [0, 0, 0, 0, 0, 12, 12]      // .
    if c == 44: return [0, 0, 0, 0, 0, 4, 8]        // ,
    if c == 45: return [0, 0, 0, 14, 0, 0, 0]       // -
    if c == 95: return [0, 0, 0, 0, 0, 0, 31]       // _
    if c == 47: return [1, 2, 2, 4, 8, 8, 16]       // /
    if c == 58: return [0, 12, 12, 0, 12, 12, 0]    // :
    if c == 64: return [14, 17, 23, 21, 23, 16, 14] // @
    if c == 33: return [4, 4, 4, 4, 4, 0, 4]        // !
    if c == 169 or c == 194: return [14, 17, 23, 20, 23, 17, 14] // (c)
    return [0, 0, 0, 0, 0, 0, 0]

fn img_watermark_text(base: RawImage, text: string, pos: string, opacity_pct: int, px_scale: int, margin: int, tr: int, tg: int, tb: int, pill: bool) -> RawImage:
    if base.ok == 0 or str_len(text) == 0:
        return base
    sc := if px_scale < 1: 2 else: px_scale
    n := str_len(text)
    pad := if pill: sc * 3 else: 0
    text_w := (n * 6 - 1) * sc
    text_h := 7 * sc
    box_w := text_w + pad * 2
    box_h := text_h + pad * 2

    op := if opacity_pct < 0: 0 else: (if opacity_pct > 100: 100 else: opacity_pct)
    fg_a := (255 * op + 50) / 100
    bg_a := (140 * op + 50) / 100

    mut offsets := vector[int]()
    if pos == "tile":
        step_x := box_w + margin * 2
        step_y := box_h + margin * 2
        mut ty := margin
        while ty < base.height:
            mut tx := margin
            while tx < base.width:
                offsets.push(tx)
                offsets.push(ty)
                tx += if step_x > 24: step_x else: 24
            ty += if step_y > 24: step_y else: 24
    else:
        (ox, oy) := wm_compute_pos(base.width, base.height, box_w, box_h, pos, margin)
        offsets.push(ox)
        offsets.push(oy)

    mut oi := 0
    while oi + 1 < list_size(offsets):
        ox := offsets[oi]
        oy := offsets[oi + 1]
        if pill:
            mut py := 0
            while py < box_h:
                by := oy + py
                if by >= 0 and by < base.height:
                    mut px := 0
                    while px < box_w:
                        bx := ox + px
                        if bx >= 0 and bx < base.width:
                            wm_blend_pixel(base.rgba, by * base.width + bx, 15, 23, 42, bg_a)
                        px += 1
                py += 1

        mut ci := 0
        while ci < n:
            ch := str_byte(text, ci)
            rows := wm_glyph_rows(ch)
            gx0 := ox + pad + ci * 6 * sc
            gy0 := oy + pad
            mut ry := 0
            while ry < 7:
                row_bits := rows[ry]
                mut rx := 0
                while rx < 5:
                    if ((row_bits >> (4 - rx)) & 1) != 0:
                        mut sy := 0
                        while sy < sc:
                            by := gy0 + ry * sc + sy
                            if by >= 0 and by < base.height:
                                mut sx := 0
                                while sx < sc:
                                    bx := gx0 + rx * sc + sx
                                    if bx >= 0 and bx < base.width:
                                        wm_blend_pixel(base.rgba, by * base.width + bx, tr, tg, tb, fg_a)
                                    sx += 1
                            sy += 1
                    rx += 1
                ry += 1
            ci += 1
        oi += 2
    return base
