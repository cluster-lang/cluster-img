// Pure-Cluster GIF87a/89a decoder (LZW + GCE transparency + interlacing).

import "src/image.cl"

model GifAnim:
    ok: int := 0
    width: int := 0
    height: int := 0
    loop_count: int := 0
    has_alpha: int := 0
    frame_rgbas: vector[ptr] := vector[ptr]()
    frame_delays: vector[int] := vector[int]()
    frame_alphas: vector[int] := vector[int]()
    err: string := ""

fn gif_fail_anim(msg: string) -> GifAnim:
    a := GifAnim()
    a.ok = 0
    a.err = msg
    return a

fn gif_skip_subblocks(data: string, pos: int) -> int:
    n := string_length(data)
    p := pos
    while p < n:
        sz := byte_at(data, p)
        p = p + 1
        if sz == 0:
            return p
        p = p + sz
    return p

fn dec_gif_anim_bytes(data: string) -> GifAnim:
    n := string_length(data)
    if n < 14:
        return gif_fail_anim("gif too short")
    hdr := img_tag4(data, 0)
    if hdr != "GIF8":
        return gif_fail_anim("not a gif")
    w := img_u16le(data, 6)
    h := img_u16le(data, 8)
    packed := byte_at(data, 10)
    has_gct := (packed >> 7) & 1
    gct_sz := 1 << ((packed & 7) + 1)
    pos := 13
    gct_off := -1
    if has_gct == 1:
        gct_off = pos
        pos = pos + gct_sz * 3
    if pos > n or w <= 0 or h <= 0:
        return gif_fail_anim("invalid gif header")
    anim := GifAnim()
    anim.width = w
    anim.height = h
    anim.loop_count = 0
    anim.frame_rgbas = vector[ptr]()
    anim.frame_delays = vector[int]()
    anim.frame_alphas = vector[int]()
    canvas := mem_alloc(w * h * 4)
    prev_canvas := mem_alloc(w * h * 4)
    pi0 := 0
    while pi0 < w * h:
        img_px(canvas, pi0, 0, 0, 0, 0)
        img_px(prev_canvas, pi0, 0, 0, 0, 0)
        pi0 = pi0 + 1
    trans_flag := 0
    trans_idx := -1
    delay_ms := 100
    dispose := 0
    while pos < n:
        blk := byte_at(data, pos)
        pos = pos + 1
        if blk == 59:
            break
        elif blk == 33:
            if pos >= n:
                break
            label := byte_at(data, pos)
            pos = pos + 1
            if label == 249 and pos + 5 <= n:
                bsz := byte_at(data, pos)
                if bsz == 4:
                    gflags := byte_at(data, pos + 1)
                    dispose = (gflags >> 2) & 7
                    trans_flag = gflags & 1
                    delay_cs := img_u16le(data, pos + 2)
                    delay_ms = delay_cs * 10
                    if delay_ms <= 0:
                        delay_ms = 100
                    trans_idx = byte_at(data, pos + 4)
                pos = gif_skip_subblocks(data, pos)
            elif label == 255 and pos + 12 <= n:
                bsz := byte_at(data, pos)
                if bsz == 11 and pos + 16 <= n:
                    app := img_tag4(data, pos + 1)
                    if app == "NETS" and byte_at(data, pos + 12) == 3 and byte_at(data, pos + 13) == 1:
                        anim.loop_count = img_u16le(data, pos + 14)
                pos = gif_skip_subblocks(data, pos)
            else:
                pos = gif_skip_subblocks(data, pos)
        elif blk == 44:
            if pos + 9 > n:
                break
            il := img_u16le(data, pos)
            it := img_u16le(data, pos + 2)
            iw := img_u16le(data, pos + 4)
            ih := img_u16le(data, pos + 6)
            ipack := byte_at(data, pos + 8)
            pos = pos + 9
            ct_off := gct_off
            if ((ipack >> 7) & 1) == 1:
                lct_sz := 1 << ((ipack & 7) + 1)
                ct_off = pos
                pos = pos + lct_sz * 3
            if ct_off < 0 or pos >= n:
                break
            interlaced := (ipack >> 6) & 1
            min_cs := byte_at(data, pos)
            pos = pos + 1
            if min_cs < 2 or min_cs > 8:
                break
            // Gather LZW sub-blocks into contiguous buffer
            zcap := n - pos + 16
            lzw_buf := mem_alloc(zcap)
            lzw_len := 0
            while pos < n:
                bsz := byte_at(data, pos)
                pos = pos + 1
                if bsz == 0:
                    break
                if pos + bsz > n:
                    bsz = n - pos
                bi := 0
                while bi < bsz:
                    ptr_write_u8(ptr_add(lzw_buf, lzw_len + bi), byte_at(data, pos + bi))
                    bi = bi + 1
                lzw_len = lzw_len + bsz
                pos = pos + bsz
            // LZW decode
            clear_code := 1 << min_cs
            eoi_code := clear_code + 1
            code_size := min_cs + 1
            next_code := eoi_code + 1
            prefix := mem_alloc(4096 * 8)
            suffix := mem_alloc(4096 * 8)
            stk := mem_alloc(4096 * 8)
            ci := 0
            while ci < clear_code:
                ptr_write(ptr_add(prefix, ci * 8), -1)
                ptr_write(ptr_add(suffix, ci * 8), ci)
                ci = ci + 1
            npix := iw * ih
            idx_out := mem_alloc(npix)
            out_pos := 0
            bitbuf := 0
            bitcnt := 0
            bpos := 0
            old_code := -1
            first_ch := 0
            done_lzw := 0
            while done_lzw == 0 and out_pos < npix:
                while bitcnt < code_size:
                    if bpos >= lzw_len:
                        done_lzw = 1
                        break
                    bitbuf = bitbuf | (ptr_read_u8(ptr_add(lzw_buf, bpos)) << bitcnt)
                    bpos = bpos + 1
                    bitcnt = bitcnt + 8
                if done_lzw == 1:
                    break
                code := bitbuf & ((1 << code_size) - 1)
                bitbuf = bitbuf >> code_size
                bitcnt = bitcnt - code_size
                if code == clear_code:
                    code_size = min_cs + 1
                    next_code = eoi_code + 1
                    old_code = -1
                elif code == eoi_code:
                    done_lzw = 1
                else:
                    in_code := code
                    sp := 0
                    if code >= next_code:
                        if old_code < 0:
                            done_lzw = 1
                            break
                        ptr_write(ptr_add(stk, sp * 8), first_ch)
                        sp = sp + 1
                        code = old_code
                    cur := code
                    while cur >= clear_code and sp < 4096:
                        ptr_write(ptr_add(stk, sp * 8), ptr_read(ptr_add(suffix, cur * 8)))
                        sp = sp + 1
                        cur = ptr_read(ptr_add(prefix, cur * 8))
                    first_ch = ptr_read(ptr_add(suffix, cur * 8))
                    ptr_write(ptr_add(stk, sp * 8), first_ch)
                    sp = sp + 1
                    while sp > 0 and out_pos < npix:
                        sp = sp - 1
                        ptr_write_u8(ptr_add(idx_out, out_pos), ptr_read(ptr_add(stk, sp * 8)))
                        out_pos = out_pos + 1
                    if old_code >= 0 and next_code < 4096:
                        ptr_write(ptr_add(prefix, next_code * 8), old_code)
                        ptr_write(ptr_add(suffix, next_code * 8), first_ch)
                        next_code = next_code + 1
                        if next_code == (1 << code_size) and code_size < 12:
                            code_size = code_size + 1
                    old_code = in_code
            mem_free(lzw_buf)
            mem_free(prefix)
            mem_free(suffix)
            mem_free(stk)
            if dispose == 3:
                pi2 := 0
                while pi2 < w * h * 4:
                    ptr_write_u8(ptr_add(prev_canvas, pi2), ptr_read_u8(ptr_add(canvas, pi2)))
                    pi2 = pi2 + 1
            if trans_flag == 1:
                anim.has_alpha = 1
            // Map decoded indices (handling interlacing)
            iy := 0
            src_row := 0
            if interlaced == 0:
                while iy < ih:
                    ix := 0
                    while ix < iw:
                        cidx := ptr_read_u8(ptr_add(idx_out, iy * iw + ix))
                        gy := it + iy
                        gx := il + ix
                        if gx >= 0 and gx < w and gy >= 0 and gy < h:
                            if trans_flag == 1 and cidx == trans_idx:
                                gi := 0
                            elif ct_off + cidx * 3 + 2 < n:
                                img_px(canvas, gy * w + gx, byte_at(data, ct_off + cidx * 3), byte_at(data, ct_off + cidx * 3 + 1), byte_at(data, ct_off + cidx * 3 + 2), 255)
                        ix = ix + 1
                    iy = iy + 1
            else:
                starts := [0, 4, 2, 1]
                steps := [8, 8, 4, 2]
                pass := 0
                while pass < 4:
                    py := starts[(pass)]
                    while py < ih:
                        ix := 0
                        while ix < iw:
                            cidx := ptr_read_u8(ptr_add(idx_out, src_row * iw + ix))
                            gy := it + py
                            gx := il + ix
                            if gx >= 0 and gx < w and gy >= 0 and gy < h:
                                if trans_flag == 1 and cidx == trans_idx:
                                    gi := 0
                                elif ct_off + cidx * 3 + 2 < n:
                                    img_px(canvas, gy * w + gx, byte_at(data, ct_off + cidx * 3), byte_at(data, ct_off + cidx * 3 + 1), byte_at(data, ct_off + cidx * 3 + 2), 255)
                            ix = ix + 1
                        src_row = src_row + 1
                        py = py + steps[(pass)]
                    pass = pass + 1
            mem_free(idx_out)
            f_rgba := mem_alloc(w * h * 4)
            pi3 := 0
            while pi3 < w * h * 4:
                ptr_write_u8(ptr_add(f_rgba, pi3), ptr_read_u8(ptr_add(canvas, pi3)))
                pi3 = pi3 + 1
            list_push(anim.frame_rgbas, f_rgba)
            list_push(anim.frame_delays, delay_ms)
            list_push(anim.frame_alphas, anim.has_alpha)
            if dispose == 2:
                dy := 0
                while dy < ih:
                    dx := 0
                    while dx < iw:
                        gx := il + dx
                        gy := it + dy
                        if gx >= 0 and gx < w and gy >= 0 and gy < h:
                            img_px(canvas, gy * w + gx, 0, 0, 0, 0)
                        dx = dx + 1
                    dy = dy + 1
                anim.has_alpha = 1
            elif dispose == 3:
                pi4 := 0
                while pi4 < w * h * 4:
                    ptr_write_u8(ptr_add(canvas, pi4), ptr_read_u8(ptr_add(prev_canvas, pi4)))
                    pi4 = pi4 + 1
            trans_flag = 0
            trans_idx = -1
            delay_ms = 100
            dispose = 0
    mem_free(canvas)
    mem_free(prev_canvas)
    if list_size(anim.frame_rgbas) == 0:
        return gif_fail_anim("gif has no image frame")
    anim.ok = 1
    return anim

fn dec_gif_bytes(data: string) -> RawImage:
    anim := dec_gif_anim_bytes(data)
    if anim.ok == 0:
        return img_fail(anim.err)
    res := RawImage()
    res.ok = 1
    res.width = anim.width
    res.height = anim.height
    res.has_alpha = anim.frame_alphas[(0)]
    res.rgba = anim.frame_rgbas[(0)]
    fi := 1
    while fi < list_size(anim.frame_rgbas):
        if anim.frame_rgbas[(fi)] != null:
            mem_free(anim.frame_rgbas[(fi)])
        fi = fi + 1
    return res
