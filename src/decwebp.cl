// Pure-Cluster WebP decoder (VP8L lossless + VP8 intra-keyframe lossy).

import "src/image.cl"
import "src/vp8_common.cl"

model Vp8lBr:
    data: string := ""
    pos: int := 0
    end: int := 0
    bitbuf: int := 0
    bitcnt: int := 0
    err: int := 0

fn vp8l_br_new(data: string, start: int, end: int) -> Vp8lBr:
    r := Vp8lBr()
    r.data = data
    r.pos = start
    r.end = end
    return r

fn vp8l_get(&r: Vp8lBr, n: int) -> int:
    if n <= 0:
        return 0
    while r.bitcnt < n:
        if r.pos >= r.end:
            r.err = 1
            return 0
        r.bitbuf = r.bitbuf | (byte_at(r.data, r.pos) << r.bitcnt)
        r.pos = r.pos + 1
        r.bitcnt = r.bitcnt + 8
    v := r.bitbuf & ((1 << n) - 1)
    r.bitbuf = r.bitbuf >> n
    r.bitcnt = r.bitcnt - n
    return v

// Flat lookup-assisted canonical Huffman decoder for VP8L (max 15 bits)
model Vp8lTree:
    is_single: int := 0
    single_sym: int := 0
    counts: vector[int] := vector[int]()
    first_code: vector[int] := vector[int]()
    first_sym: vector[int] := vector[int]()
    syms: vector[int] := vector[int]()

fn vp8l_tree_from_lens(lens_p: ptr, nsym: int) -> Vp8lTree:
    t := Vp8lTree()
    t.counts = vector[int]()
    t.first_code = vector[int]()
    t.first_sym = vector[int]()
    t.syms = vector[int]()
    i := 0
    while i <= 15:
        list_push(t.counts, 0)
        list_push(t.first_code, 0)
        list_push(t.first_sym, 0)
        i = i + 1
    nact := 0
    last_s := 0
    i = 0
    while i < nsym:
        l := ptr_read(ptr_add(lens_p, i * 8))
        if l > 0 and l <= 15:
            t.counts[(l)] = t.counts[(l)] + 1
            nact = nact + 1
            last_s = i
        i = i + 1
    if nact <= 1:
        t.is_single = 1
        t.single_sym = last_s
        return t
    code := 0
    off := 0
    b := 1
    while b <= 15:
        code = (code + t.counts[(b - 1)]) << 1
        t.first_code[(b)] = code
        t.first_sym[(b)] = off
        off = off + t.counts[(b)]
        b = b + 1
    i = 0
    while i < off:
        list_push(t.syms, 0)
        i = i + 1
    cur_off := mem_alloc(16 * 8)
    b = 0
    while b <= 15:
        ptr_write(ptr_add(cur_off, b * 8), t.first_sym[(b)])
        b = b + 1
    i = 0
    while i < nsym:
        l := ptr_read(ptr_add(lens_p, i * 8))
        if l > 0 and l <= 15:
            p := ptr_read(ptr_add(cur_off, l * 8))
            t.syms[(p)] = i
            ptr_write(ptr_add(cur_off, l * 8), p + 1)
        i = i + 1
    mem_free(cur_off)
    return t

fn vp8l_read_sym(&r: Vp8lBr, &t: Vp8lTree) -> int:
    if t.is_single == 1:
        return t.single_sym
    code := 0
    l := 1
    while l <= 15:
        code = (code << 1) | vp8l_get(r, 1)
        if r.err == 1:
            return 0
        cnt := t.counts[(l)]
        fc := t.first_code[(l)]
        if cnt > 0 and code >= fc and code < fc + cnt:
            return t.syms[(t.first_sym[(l)] + (code - fc))]
        l = l + 1
    r.err = 1
    return 0

fn vp8l_read_tree(&r: Vp8lBr, nsym: int) -> Vp8lTree:
    simple := vp8l_get(r, 1)
    lens := mem_alloc(nsym * 8)
    i := 0
    while i < nsym:
        ptr_write(ptr_add(lens, i * 8), 0)
        i = i + 1
    if simple == 1:
        num_s := vp8l_get(r, 1) + 1
        is_8 := vp8l_get(r, 1)
        s0 := 0
        if is_8 == 1:
            s0 = vp8l_get(r, 8)
        else:
            s0 = vp8l_get(r, 1)
        if num_s == 1:
            t := Vp8lTree()
            t.is_single = 1
            t.single_sym = s0
            mem_free(lens)
            return t
        s1 := vp8l_get(r, 8)
        if s0 < nsym:
            ptr_write(ptr_add(lens, s0 * 8), 1)
        if s1 < nsym:
            ptr_write(ptr_add(lens, s1 * 8), 1)
        t := vp8l_tree_from_lens(lens, nsym)
        mem_free(lens)
        return t
    cl_order := [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
    num_cl := vp8l_get(r, 4) + 4
    cl_lens := mem_alloc(19 * 8)
    i = 0
    while i < 19:
        ptr_write(ptr_add(cl_lens, i * 8), 0)
        i = i + 1
    i = 0
    while i < num_cl and i < 19:
        ptr_write(ptr_add(cl_lens, cl_order[(i)] * 8), vp8l_get(r, 3))
        i = i + 1
    cl_tree := vp8l_tree_from_lens(cl_lens, 19)
    mem_free(cl_lens)
    max_sym := nsym
    umax := vp8l_get(r, 1)
    if umax == 1:
        lbits := 2 + 2 * vp8l_get(r, 3)
        max_sym = vp8l_get(r, lbits) + 2
        if max_sym > nsym:
            max_sym = nsym
    si := 0
    prev := 8
    while si < max_sym and r.err == 0:
        s := vp8l_read_sym(r, cl_tree)
        if s < 16:
            ptr_write(ptr_add(lens, si * 8), s)
            if s != 0:
                prev = s
            si = si + 1
        elif s == 16:
            rep := vp8l_get(r, 2) + 3
            ri := 0
            while ri < rep and si < max_sym:
                ptr_write(ptr_add(lens, si * 8), prev)
                si = si + 1
                ri = ri + 1
        elif s == 17:
            rep := vp8l_get(r, 3) + 3
            si = si + rep
        else:
            rep := vp8l_get(r, 7) + 11
            si = si + rep
    t := vp8l_tree_from_lens(lens, nsym)
    mem_free(lens)
    return t

fn vp8l_read_prefix(&r: Vp8lBr, sym: int) -> int:
    if sym < 4:
        return sym + 1
    eb := (sym - 2) >> 1
    off := (2 + (sym & 1)) << eb
    return off + vp8l_get(r, eb) + 1

fn dec_vp8l_chunk(data: string, start: int, end: int) -> RawImage:
    if start + 5 > end or byte_at(data, start) != 47:
        return img_fail("invalid vp8l signature")
    r := vp8l_br_new(data, start + 1, end)
    w := vp8l_get(r, 14) + 1
    h := vp8l_get(r, 14) + 1
    has_a := vp8l_get(r, 1)
    _ver := vp8l_get(r, 3)
    has_sub_green := 0
    while vp8l_get(r, 1) == 1 and r.err == 0:
        ttyp := vp8l_get(r, 2)
        if ttyp == 2:
            has_sub_green = 1
        else:
            return img_fail("unsupported vp8l transform")
    cc_used := vp8l_get(r, 1)
    cc_bits := 0
    if cc_used == 1:
        cc_bits = vp8l_get(r, 4)
        return img_fail("vp8l color cache not supported in decoder")
    meta := vp8l_get(r, 1)
    if meta == 1:
        return img_fail("vp8l meta prefix not supported in decoder")
    t_gl := vp8l_read_tree(r, 280)
    t_r := vp8l_read_tree(r, 256)
    t_b := vp8l_read_tree(r, 256)
    t_a := vp8l_read_tree(r, 256)
    t_d := vp8l_read_tree(r, 40)
    if r.err == 1:
        return img_fail("vp8l header decode error")
    npix := w * h
    rgba := mem_alloc(npix * 4)
    p := 0
    while p < npix and r.err == 0:
        g := vp8l_read_sym(r, t_gl)
        if g < 256:
            rv := vp8l_read_sym(r, t_r)
            bv := vp8l_read_sym(r, t_b)
            av := vp8l_read_sym(r, t_a)
            if has_sub_green == 1:
                rv = (rv + g) & 255
                bv = (bv + g) & 255
            img_px(rgba, p, rv, g, bv, av)
            p = p + 1
        else:
            mlen := vp8l_read_prefix(r, g - 256)
            dsym := vp8l_read_sym(r, t_d)
            dcode := vp8l_read_prefix(r, dsym)
            dist := 1
            if dcode > 120:
                dist = dcode - 120
            else:
                // 2D distance map fallback for 1..120
                dist = dcode
            if dist > p:
                dist = p
            mi := 0
            while mi < mlen and p < npix:
                so := (p - dist) * 4
                doff := p * 4
                ptr_write_u8(ptr_add(rgba, doff), ptr_read_u8(ptr_add(rgba, so)))
                ptr_write_u8(ptr_add(rgba, doff + 1), ptr_read_u8(ptr_add(rgba, so + 1)))
                ptr_write_u8(ptr_add(rgba, doff + 2), ptr_read_u8(ptr_add(rgba, so + 2)))
                ptr_write_u8(ptr_add(rgba, doff + 3), ptr_read_u8(ptr_add(rgba, so + 3)))
                p = p + 1
                mi = mi + 1
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = has_a
    res.rgba = rgba
    return res

fn dec_webp_bytes(data: string) -> RawImage:
    n := string_length(data)
    if n < 20 or img_tag4(data, 0) != "RIFF" or img_tag4(data, 8) != "WEBP":
        return img_fail("not a webp")
    pos := 12
    mut res := img_fail("unsupported webp chunk (only VP8L/VP8)")
    mut has_img := false
    mut exif := ""
    mut iccp := ""
    mut xmp := ""
    while pos + 8 <= n:
        tag := img_tag4(data, pos)
        csz := img_u32le(data, pos + 4)
        cend := pos + 8 + csz
        if cend > n:
            cend = n
        if tag == "VP8L" and not has_img:
            res = dec_vp8l_chunk(data, pos + 8, cend)
            has_img = true
        elif tag == "VP8 " and not has_img:
            res = dec_vp8_chunk(data, pos + 8, cend)
            has_img = true
        elif tag == "EXIF" and cend > pos + 8:
            exif = substring(data, pos + 8, cend - (pos + 8))
        elif tag == "ICCP" and cend > pos + 8:
            iccp = substring(data, pos + 8, cend - (pos + 8))
        elif tag == "XMP " and cend > pos + 8:
            xmp = substring(data, pos + 8, cend - (pos + 8))
        pos = pos + 8 + csz + (csz & 1)
    if res.ok == 1:
        res.exif_bytes = exif
        res.iccp_bytes = iccp
        res.xmp_bytes = xmp
    return res

// RFC 6386 VP8 Keyframe Decoder
fn vp8_tree_read(&d: Vp8BoolDec, &tree: vector[int], &probs: vector[int]) -> int:
    node := 0
    while node >= 0:
        b := vp8d_get(d, probs[(node >> 1)])
        node = tree[(node + b)]
    return -node

fn vp8_decode_coefs(&d: Vp8BoolDec, ptype: int, first_c: int, ctx: int, dq_dc: int, dq_ac: int, &cprobs: vector[int], out_blk: ptr) -> int:
    i := 0
    while i < 16:
        ptr_write(ptr_add(out_blk, i * 8), 0)
        i = i + 1
    // Coeff tree (RFC 6386 Section 13.2): EOB=0, 0=1, 1=2, 2=3, 3=4, 4=5, cat1..6 = 6..11
    // Nodes: positive = next idx, negative = -token - 1
    c_tree := [-1, 2, -2, 4, -3, 6, 8, 12, -4, 10, -5, -6, 14, 16, -7, -8, 18, 20, -9, -10, -11, -12]
    cat1_p := [159]
    cat2_p := [165, 145]
    cat3_p := [173, 148, 140]
    cat4_p := [176, 155, 140, 135]
    cat5_p := [180, 157, 141, 134, 130]
    cat6_p := [254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129]
    ci := first_c
    c_ctx := ctx
    has_nz := 0
    skip_eob := 0
    while ci < 16:
        band := vp8_band(ci)
        p_off := ((ptype * 8 + band) * 3 + c_ctx) * 11
        node := 0
        if skip_eob == 1:
            node = 2
        while node >= 0:
            b := vp8d_get(d, cprobs[(p_off + (node >> 1))])
            node = c_tree[(node + b)]
        tok := -node - 1
        if tok == 0:
            break
        if tok == 1:
            c_ctx = 0
            skip_eob = 1
            ci = ci + 1
            continue
        skip_eob = 0
        val := 0
        if tok >= 2 and tok <= 5:
            val = tok - 1
        elif tok == 6:
            val = 5 + vp8d_get(d, cat1_p[(0)])
        elif tok == 7:
            val = 7 + (vp8d_get(d, cat2_p[(0)]) << 1) + vp8d_get(d, cat2_p[(1)])
        elif tok == 8:
            val = 11 + (vp8d_get(d, cat3_p[(0)]) << 2) + (vp8d_get(d, cat3_p[(1)]) << 1) + vp8d_get(d, cat3_p[(2)])
        elif tok == 9:
            val = 19 + (vp8d_get(d, cat4_p[(0)]) << 3) + (vp8d_get(d, cat4_p[(1)]) << 2) + (vp8d_get(d, cat4_p[(2)]) << 1) + vp8d_get(d, cat4_p[(3)])
        elif tok == 10:
            val = 35 + (vp8d_get(d, cat5_p[(0)]) << 4) + (vp8d_get(d, cat5_p[(1)]) << 3) + (vp8d_get(d, cat5_p[(2)]) << 2) + (vp8d_get(d, cat5_p[(3)]) << 1) + vp8d_get(d, cat5_p[(4)])
        else:
            k6 := 0
            v6 := 0
            while k6 < 11:
                v6 = (v6 << 1) | vp8d_get(d, cat6_p[(k6)])
                k6 = k6 + 1
            val = 67 + v6
        if vp8d_get(d, 128) != 0:
            val = -val
        dq := dq_ac
        if ci == 0:
            dq = dq_dc
        zi := vp8_zz(ci)
        ptr_write(ptr_add(out_blk, zi * 8), val * dq)
        has_nz = 1
        c_ctx = 1
        if val > 1 or val < -1:
            c_ctx = 2
        ci = ci + 1
    return has_nz

fn vp8_pred_16x16(plane: ptr, stride: int, x0: int, y0: int, mode: int, sz: int):
    // Predict sz x sz block (sz=16 for Y, sz=8 for U/V)
    if mode == 0:
        // DC_PRED
        sum := 0
        cnt := 0
        if y0 > 0:
            x := 0
            while x < sz:
                sum = sum + ptr_read_u8(ptr_add(plane, (y0 - 1) * stride + x0 + x))
                x = x + 1
            cnt = cnt + sz
        if x0 > 0:
            y := 0
            while y < sz:
                sum = sum + ptr_read_u8(ptr_add(plane, (y0 + y) * stride + x0 - 1))
                y = y + 1
            cnt = cnt + sz
        dc := 128
        if cnt > 0:
            dc = (sum + (cnt >> 1)) / cnt
        y := 0
        while y < sz:
            x := 0
            while x < sz:
                ptr_write_u8(ptr_add(plane, (y0 + y) * stride + x0 + x), dc)
                x = x + 1
            y = y + 1
    elif mode == 1:
        // V_PRED
        y := 0
        while y < sz:
            x := 0
            while x < sz:
                v := 127
                if y0 > 0:
                    v = ptr_read_u8(ptr_add(plane, (y0 - 1) * stride + x0 + x))
                ptr_write_u8(ptr_add(plane, (y0 + y) * stride + x0 + x), v)
                x = x + 1
            y = y + 1
    elif mode == 2:
        // H_PRED
        y := 0
        while y < sz:
            v := 129
            if x0 > 0:
                v = ptr_read_u8(ptr_add(plane, (y0 + y) * stride + x0 - 1))
            x := 0
            while x < sz:
                ptr_write_u8(ptr_add(plane, (y0 + y) * stride + x0 + x), v)
                x = x + 1
            y = y + 1
    else:
        // TM_PRED
        tl := 128
        if x0 > 0 and y0 > 0:
            tl = ptr_read_u8(ptr_add(plane, (y0 - 1) * stride + x0 - 1))
        elif y0 > 0:
            tl = 129
        elif x0 > 0:
            tl = 127
        y := 0
        while y < sz:
            left := 129
            if x0 > 0:
                left = ptr_read_u8(ptr_add(plane, (y0 + y) * stride + x0 - 1))
            x := 0
            while x < sz:
                above := 127
                if y0 > 0:
                    above = ptr_read_u8(ptr_add(plane, (y0 - 1) * stride + x0 + x))
                ptr_write_u8(ptr_add(plane, (y0 + y) * stride + x0 + x), img_clamp8(left + above - tl))
                x = x + 1
            y = y + 1

fn dec_vp8_chunk(data: string, start: int, end: int) -> RawImage:
    if start + 10 > end:
        return img_fail("vp8 chunk too short")
    ftag := byte_at(data, start) | (byte_at(data, start + 1) << 8) | (byte_at(data, start + 2) << 16)
    kf := ftag & 1
    if kf != 0:
        return img_fail("vp8 not a keyframe")
    p0_len := ftag >> 5
    if byte_at(data, start + 3) != 157 or byte_at(data, start + 4) != 1 or byte_at(data, start + 5) != 42:
        return img_fail("vp8 invalid start code")
    w := img_u16le(data, start + 6) & 16383
    h := img_u16le(data, start + 8) & 16383
    p0_start := start + 10
    p0_end := p0_start + p0_len
    if p0_end > end or w <= 0 or h <= 0:
        return img_fail("vp8 invalid header dimensions")
    d0 := vp8d_new(data, p0_start, p0_end)
    _cs := vp8d_get(d0, 128)
    _clamp := vp8d_get(d0, 128)
    // Segmentation
    seg_en := vp8d_get(d0, 128)
    seg_q := [0, 0, 0, 0]
    seg_abs := 0
    if seg_en != 0:
        upd_map := vp8d_get(d0, 128)
        upd_data := vp8d_get(d0, 128)
        if upd_data != 0:
            seg_abs = vp8d_get(d0, 128)
            si := 0
            while si < 4:
                if vp8d_get(d0, 128) != 0:
                    seg_q[(si)] = vp8d_slit(d0, 7)
                si = si + 1
            si = 0
            while si < 4:
                if vp8d_get(d0, 128) != 0:
                    _lf := vp8d_slit(d0, 6)
                si = si + 1
        if upd_map != 0:
            si := 0
            while si < 3:
                if vp8d_get(d0, 128) != 0:
                    _sp := vp8d_lit(d0, 8)
                si = si + 1
    // Loop filter
    _ft := vp8d_get(d0, 128)
    _lfl := vp8d_lit(d0, 6)
    _sh := vp8d_lit(d0, 3)
    if vp8d_get(d0, 128) != 0:
        if vp8d_get(d0, 128) != 0:
            ri := 0
            while ri < 4:
                if vp8d_get(d0, 128) != 0:
                    _rd := vp8d_slit(d0, 6)
                ri = ri + 1
            ri = 0
            while ri < 4:
                if vp8d_get(d0, 128) != 0:
                    _md := vp8d_slit(d0, 6)
                ri = ri + 1
    // Partitions
    log2_parts := vp8d_lit(d0, 2)
    nparts := 1 << log2_parts
    part_starts := vector[int]()
    part_ends := vector[int]()
    p_cur := p0_end + (nparts - 1) * 3
    pi := 0
    while pi < nparts - 1:
        psz_off := p0_end + pi * 3
        psz := byte_at(data, psz_off) | (byte_at(data, psz_off + 1) << 8) | (byte_at(data, psz_off + 2) << 16)
        list_push(part_starts, p_cur)
        list_push(part_ends, p_cur + psz)
        p_cur = p_cur + psz
        pi = pi + 1
    list_push(part_starts, p_cur)
    list_push(part_ends, end)
    // Quantizer
    y_ac_qi := vp8d_lit(d0, 7)
    y_dc_d := 0
    if vp8d_get(d0, 128) != 0: y_dc_d = vp8d_slit(d0, 4)
    y2_dc_d := 0
    if vp8d_get(d0, 128) != 0: y2_dc_d = vp8d_slit(d0, 4)
    y2_ac_d := 0
    if vp8d_get(d0, 128) != 0: y2_ac_d = vp8d_slit(d0, 4)
    uv_dc_d := 0
    if vp8d_get(d0, 128) != 0: uv_dc_d = vp8d_slit(d0, 4)
    uv_ac_d := 0
    if vp8d_get(d0, 128) != 0: uv_ac_d = vp8d_slit(d0, 4)
    _ref := vp8d_get(d0, 128)
    cprobs := vp8_default_coef_probs()
    uprobs := vp8_coef_update_probs()
    ui := 0
    while ui < 1056:
        if vp8d_get(d0, uprobs[(ui)]) != 0:
            cprobs[(ui)] = vp8d_lit(d0, 8)
        ui = ui + 1
    mb_no_skip := vp8d_get(d0, 128)
    prob_skip := 0
    if mb_no_skip != 0:
        prob_skip = vp8d_lit(d0, 8)
    mb_w := (w + 15) / 16
    mb_h := (h + 15) / 16
    yw := mb_w * 16
    yh := mb_h * 16
    uvw := mb_w * 8
    uvh := mb_h * 8
    y_plane := mem_alloc(yw * yh)
    u_plane := mem_alloc(uvw * uvh)
    v_plane := mem_alloc(uvw * uvh)
    // Partition decoders
    p_decs := vector[Vp8BoolDec]()
    pi = 0
    while pi < nparts:
        list_push(p_decs, vp8d_new(data, part_starts[(pi)], part_ends[(pi)]))
        pi = pi + 1
    y_mode_tree := [-0, 2, -1, 4, -2, 6, -3, -4]
    uv_mode_tree := [-0, 2, -1, 4, -2, -3]
    ym_probs := [145, 156, 163, 128]
    uvm_probs := [142, 114, 183]
    // Top/left nz context
    top_y := mem_alloc(mb_w * 4 * 8)
    top_u := mem_alloc(mb_w * 2 * 8)
    top_v := mem_alloc(mb_w * 2 * 8)
    top_y2 := mem_alloc(mb_w * 8)
    zi := 0
    while zi < mb_w * 4:
        ptr_write(ptr_add(top_y, zi * 8), 0)
        zi = zi + 1
    zi = 0
    while zi < mb_w * 2:
        ptr_write(ptr_add(top_u, zi * 8), 0)
        ptr_write(ptr_add(top_v, zi * 8), 0)
        zi = zi + 1
    zi = 0
    while zi < mb_w:
        ptr_write(ptr_add(top_y2, zi * 8), 0)
        zi = zi + 1
    blk := mem_alloc(16 * 8)
    y2_blk := mem_alloc(16 * 8)
    y2_out := mem_alloc(16 * 8)
    y_dc_q := vp8_dc_q(y_ac_qi + y_dc_d)
    y_ac_q := vp8_ac_q(y_ac_qi)
    y2_dc_q := vp8_dc_q(y_ac_qi + y2_dc_d) * 2
    y2_ac_q := vp8_ac_q(y_ac_qi + y2_ac_d) * 155 / 100
    if y2_ac_q < 8:
        y2_ac_q = 8
    uv_dc_q := vp8_dc_q(y_ac_qi + uv_dc_d)
    uv_ac_q := vp8_ac_q(y_ac_qi + uv_ac_d)
    mby := 0
    while mby < mb_h:
        pd := p_decs[(mby % nparts)]
        left_y := [0, 0, 0, 0]
        left_u := [0, 0]
        left_v := [0, 0]
        left_y2 := 0
        mbx := 0
        while mbx < mb_w:
            seg_id := 0
            if seg_en != 0 and mb_no_skip != 0:
                // skip unused
                seg_id = 0
            mb_skip := 0
            if mb_no_skip != 0:
                mb_skip = vp8d_get(d0, prob_skip)
            ym := 4
            if vp8d_get(d0, ym_probs[(0)]) == 0:
                ym = 4
            elif vp8d_get(d0, ym_probs[(1)]) == 0:
                if vp8d_get(d0, ym_probs[(2)]) == 0:
                    ym = 0
                else:
                    ym = 1
            else:
                if vp8d_get(d0, ym_probs[(3)]) == 0:
                    ym = 2
                else:
                    ym = 3
            bmodes := [0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
            if ym == 4:
                bi := 0
                while bi < 16:
                    // consume B_PRED mode tree (9 bits max)
                    bm_probs := [231, 120, 48, 89, 115, 113, 120, 152, 112]
                    bm_tree := [-1, 2, -2, 4, -3, 6, 8, 12, -4, 10, -5, -6, -7, 14, -8, 16, -9, -10]
                    bmodes[(bi)] = vp8_tree_read(d0, bm_tree, bm_probs) - 1
                    bi = bi + 1
            uvm := 0
            if vp8d_get(d0, uvm_probs[(0)]) != 0:
                if vp8d_get(d0, uvm_probs[(1)]) == 0:
                    uvm = 1
                elif vp8d_get(d0, uvm_probs[(2)]) == 0:
                    uvm = 2
                else:
                    uvm = 3
            // Predict Y, U, V
            pm := ym
            if pm == 4:
                pm = 0
            vp8_pred_16x16(y_plane, yw, mbx * 16, mby * 16, pm, 16)
            vp8_pred_16x16(u_plane, uvw, mbx * 8, mby * 8, uvm, 8)
            vp8_pred_16x16(v_plane, uvw, mbx * 8, mby * 8, uvm, 8)
            if mb_skip == 1:
                left_y2 = 0
                ptr_write(ptr_add(top_y2, mbx * 8), 0)
                bi := 0
                while bi < 4:
                    left_y[(bi)] = 0
                    ptr_write(ptr_add(top_y, (mbx * 4 + bi) * 8), 0)
                    bi = bi + 1
                bi = 0
                while bi < 2:
                    left_u[(bi)] = 0
                    left_v[(bi)] = 0
                    ptr_write(ptr_add(top_u, (mbx * 2 + bi) * 8), 0)
                    ptr_write(ptr_add(top_v, (mbx * 2 + bi) * 8), 0)
                    bi = bi + 1
            else:
                has_y2 := 1
                if ym == 4:
                    has_y2 = 0
                zi = 0
                while zi < 16:
                    ptr_write(ptr_add(y2_out, zi * 8), 0)
                    zi = zi + 1
                if has_y2 == 1:
                    nz2 := vp8_decode_coefs(pd, 1, 0, left_y2 + ptr_read(ptr_add(top_y2, mbx * 8)), y2_dc_q, y2_ac_q, cprobs, y2_blk)
                    left_y2 = nz2
                    ptr_write(ptr_add(top_y2, mbx * 8), nz2)
                    vp8_iwht4x4(y2_blk, y2_out)
                pt_y := 0
                fc_y := 1
                if has_y2 == 0:
                    pt_y = 3
                    fc_y = 0
                by := 0
                while by < 4:
                    bx := 0
                    while bx < 4:
                        ctx_y := left_y[(by)] + ptr_read(ptr_add(top_y, (mbx * 4 + bx) * 8))
                        nzy := vp8_decode_coefs(pd, pt_y, fc_y, ctx_y, y_dc_q, y_ac_q, cprobs, blk)
                        if has_y2 == 1:
                            dc2 := ptr_read(ptr_add(y2_out, (by * 4 + bx) * 8))
                            ptr_write(blk, dc2)
                        left_y[(by)] = nzy
                        ptr_write(ptr_add(top_y, (mbx * 4 + bx) * 8), nzy)
                        if nzy != 0 or (has_y2 == 1 and ptr_read(blk) != 0):
                            vp8_idct4x4(blk, ptr_add(y_plane, (mby * 16 + by * 4) * yw + mbx * 16 + bx * 4), yw)
                        bx = bx + 1
                    by = by + 1
                // U blocks
                by = 0
                while by < 2:
                    bx := 0
                    while bx < 2:
                        ctx_u := left_u[(by)] + ptr_read(ptr_add(top_u, (mbx * 2 + bx) * 8))
                        nzu := vp8_decode_coefs(pd, 2, 0, ctx_u, uv_dc_q, uv_ac_q, cprobs, blk)
                        left_u[(by)] = nzu
                        ptr_write(ptr_add(top_u, (mbx * 2 + bx) * 8), nzu)
                        if nzu != 0:
                            vp8_idct4x4(blk, ptr_add(u_plane, (mby * 8 + by * 4) * uvw + mbx * 8 + bx * 4), uvw)
                        bx = bx + 1
                    by = by + 1
                // V blocks
                by = 0
                while by < 2:
                    bx := 0
                    while bx < 2:
                        ctx_v := left_v[(by)] + ptr_read(ptr_add(top_v, (mbx * 2 + bx) * 8))
                        nzv := vp8_decode_coefs(pd, 2, 0, ctx_v, uv_dc_q, uv_ac_q, cprobs, blk)
                        left_v[(by)] = nzv
                        ptr_write(ptr_add(top_v, (mbx * 2 + bx) * 8), nzv)
                        if nzv != 0:
                            vp8_idct4x4(blk, ptr_add(v_plane, (mby * 8 + by * 4) * uvw + mbx * 8 + bx * 4), uvw)
                        bx = bx + 1
                    by = by + 1
            mbx = mbx + 1
        p_decs[(mby % nparts)] = pd
        mby = mby + 1
    rgba := mem_alloc(w * h * 4)
    y := 0
    while y < h:
        x := 0
        while x < w:
            yy := ptr_read_u8(ptr_add(y_plane, y * yw + x))
            uu := ptr_read_u8(ptr_add(u_plane, (y / 2) * uvw + (x / 2))) - 128
            vv := ptr_read_u8(ptr_add(v_plane, (y / 2) * uvw + (x / 2))) - 128
            // BT.601 YCbCr -> RGB
            c := yy - 16
            r := img_clamp8((298 * c + 409 * vv + 128) >> 8)
            g := img_clamp8((298 * c - 100 * uu - 208 * vv + 128) >> 8)
            b := img_clamp8((298 * c + 516 * uu + 128) >> 8)
            img_px(rgba, y * w + x, r, g, b, 255)
            x = x + 1
        y = y + 1
    mem_free(blk)
    mem_free(y2_blk)
    mem_free(y2_out)
    mem_free(top_y)
    mem_free(top_u)
    mem_free(top_v)
    mem_free(top_y2)
    mem_free(y_plane)
    mem_free(u_plane)
    mem_free(v_plane)
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = 0
    res.rgba = rgba
    return res
