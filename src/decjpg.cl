// Pure-Cluster Baseline DCT JPEG decoder (SOF0: 4:4:4, 4:2:2, 4:2:0, Grayscale).

import "src/image.cl"

model JpgHuff:
    mincode: vector[int] := vector[int]()
    maxcode: vector[int] := vector[int]()
    valptr: vector[int] := vector[int]()
    huffval: vector[int] := vector[int]()
    ok: int := 0

model JpgComp:
    id: int := 0
    hsamp: int := 1
    vsamp: int := 1
    qt_id: int := 0
    dc_id: int := 0
    ac_id: int := 0
    dc_pred: int := 0

model JpgState:
    data: string := ""
    pos: int := 0
    bitbuf: int := 0
    bitcnt: int := 0
    err: int := 0

fn jpg_zz(i: int) -> int:
    zz := [0, 1, 8, 16, 9, 2, 3, 10, 17, 24, 32, 25, 18, 11, 4, 5, 12, 19, 26, 33, 40, 48, 41, 34, 27, 20, 13, 6, 7, 14, 21, 28, 35, 42, 49, 56, 57, 50, 43, 36, 29, 22, 15, 23, 30, 37, 44, 51, 58, 59, 52, 45, 38, 31, 39, 46, 53, 60, 61, 54, 47, 55, 62, 63]
    return zz[(i)]

fn jpg_build_huff(&bits: vector[int], &vals: vector[int]) -> JpgHuff:
    h := JpgHuff()
    h.mincode = vector[int]()
    h.maxcode = vector[int]()
    h.valptr = vector[int]()
    h.huffval = vector[int]()
    i := 0
    while i <= 16:
        list_push(h.mincode, 0)
        list_push(h.maxcode, -1)
        list_push(h.valptr, 0)
        i = i + 1
    i = 0
    while i < list_size(vals):
        list_push(h.huffval, vals[(i)])
        i = i + 1
    code := 0
    p := 0
    l := 1
    while l <= 16:
        cnt := bits[(l)]
        if cnt > 0:
            h.valptr[(l)] = p
            h.mincode[(l)] = code
            p = p + cnt
            h.maxcode[(l)] = code + cnt - 1
            code = code + cnt
        code = code << 1
        l = l + 1
    h.ok = 1
    return h

fn jpg_next_byte(&st: JpgState) -> int:
    n := string_length(st.data)
    if st.pos >= n:
        st.err = 1
        return 0
    b := byte_at(st.data, st.pos)
    st.pos = st.pos + 1
    if b == 255:
        while st.pos < n and byte_at(st.data, st.pos) == 255:
            st.pos = st.pos + 1
        if st.pos < n:
            m := byte_at(st.data, st.pos)
            if m == 0:
                st.pos = st.pos + 1
            elif m >= 208 and m <= 215:
                st.pos = st.pos + 1
                return jpg_next_byte(st)
            else:
                st.pos = st.pos - 1
    return b

fn jpg_bits(&st: JpgState, nbits: int) -> int:
    if nbits == 0:
        return 0
    while st.bitcnt < nbits:
        nb := jpg_next_byte(st)
        st.bitbuf = (st.bitbuf << 8) | nb
        st.bitcnt = st.bitcnt + 8
    st.bitcnt = st.bitcnt - nbits
    v := (st.bitbuf >> st.bitcnt) & ((1 << nbits) - 1)
    return v

fn jpg_extend(v: int, nbits: int) -> int:
    if nbits == 0:
        return 0
    vt := 1 << (nbits - 1)
    if v < vt:
        return v + (-1 << nbits) + 1
    return v

fn jpg_huff_decode(&st: JpgState, &h: JpgHuff) -> int:
    code := 0
    l := 1
    while l <= 16:
        code = (code << 1) | jpg_bits(st, 1)
        if code <= h.maxcode[(l)]:
            idx := h.valptr[(l)] + (code - h.mincode[(l)])
            if idx >= 0 and idx < list_size(h.huffval):
                return h.huffval[(idx)]
            st.err = 1
            return 0
        l = l + 1
    st.err = 1
    return 0

// Exact fixed-point 1D IDCT (12-bit scaled)
fn jpg_idct_1d(b: ptr, stride: int, is_col: int):
    // Constants scaled by 4096: cos(k*pi/16)*sqrt(2)
    c1 := 5681
    c2 := 5352
    c3 := 4816
    c4 := 4096
    c5 := 3218
    c6 := 2217
    c7 := 1130
    if is_col == 0:
        // rows: shift right by 11 + rounding
        i := 0
        while i < 8:
            o := i * 8
            x0 := ptr_read(ptr_add(b, o * 8))
            x1 := ptr_read(ptr_add(b, (o + 1) * 8))
            x2 := ptr_read(ptr_add(b, (o + 2) * 8))
            x3 := ptr_read(ptr_add(b, (o + 3) * 8))
            x4 := ptr_read(ptr_add(b, (o + 4) * 8))
            x5 := ptr_read(ptr_add(b, (o + 5) * 8))
            x6 := ptr_read(ptr_add(b, (o + 6) * 8))
            x7 := ptr_read(ptr_add(b, (o + 7) * 8))
            // Wait: standard Loeffler/matrix form is cleaner:
            r0 := x0 * c4 + x2 * c2 + x4 * c4 + x6 * c6
            r1 := x0 * c4 + x2 * c6 - x4 * c4 - x6 * c2
            r2 := x0 * c4 - x2 * c6 - x4 * c4 + x6 * c2
            r3 := x0 * c4 - x2 * c2 + x4 * c4 - x6 * c6
            p0 := x1 * c1 + x3 * c3 + x5 * c5 + x7 * c7
            p1 := x1 * c3 - x3 * c7 - x5 * c1 - x7 * c5
            p2 := x1 * c5 - x3 * c1 + x5 * c7 + x7 * c3
            p3 := x1 * c7 - x3 * c5 + x5 * c3 - x7 * c1
            ptr_write(ptr_add(b, o * 8), (r0 + p0 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 1) * 8), (r1 + p1 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 2) * 8), (r2 + p2 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 3) * 8), (r3 + p3 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 4) * 8), (r3 - p3 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 5) * 8), (r2 - p2 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 6) * 8), (r1 - p1 + 4096) >> 13)
            ptr_write(ptr_add(b, (o + 7) * 8), (r0 - p0 + 4096) >> 13)
            i = i + 1
    else:
        i := 0
        while i < 8:
            x0 := ptr_read(ptr_add(b, i * 8))
            x1 := ptr_read(ptr_add(b, (8 + i) * 8))
            x2 := ptr_read(ptr_add(b, (16 + i) * 8))
            x3 := ptr_read(ptr_add(b, (24 + i) * 8))
            x4 := ptr_read(ptr_add(b, (32 + i) * 8))
            x5 := ptr_read(ptr_add(b, (40 + i) * 8))
            x6 := ptr_read(ptr_add(b, (48 + i) * 8))
            x7 := ptr_read(ptr_add(b, (56 + i) * 8))
            r0 := x0 * c4 + x2 * c2 + x4 * c4 + x6 * c6
            r1 := x0 * c4 + x2 * c6 - x4 * c4 - x6 * c2
            r2 := x0 * c4 - x2 * c6 - x4 * c4 + x6 * c2
            r3 := x0 * c4 - x2 * c2 + x4 * c4 - x6 * c6
            p0 := x1 * c1 + x3 * c3 + x5 * c5 + x7 * c7
            p1 := x1 * c3 - x3 * c7 - x5 * c1 - x7 * c5
            p2 := x1 * c5 - x3 * c1 + x5 * c7 + x7 * c3
            p3 := x1 * c7 - x3 * c5 + x5 * c3 - x7 * c1
            ptr_write(ptr_add(b, i * 8), img_clamp8(((r0 + p0 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (8 + i) * 8), img_clamp8(((r1 + p1 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (16 + i) * 8), img_clamp8(((r2 + p2 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (24 + i) * 8), img_clamp8(((r3 + p3 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (32 + i) * 8), img_clamp8(((r3 - p3 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (40 + i) * 8), img_clamp8(((r2 - p2 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (48 + i) * 8), img_clamp8(((r1 - p1 + 8192) >> 14) + 128))
            ptr_write(ptr_add(b, (56 + i) * 8), img_clamp8(((r0 - p0 + 8192) >> 14) + 128))
            i = i + 1

fn jpg_decode_block(&st: JpgState, &dc_h: JpgHuff, &ac_h: JpgHuff, qt: ptr, &dc_pred: int, blk: ptr):
    i := 0
    while i < 64:
        ptr_write(ptr_add(blk, i * 8), 0)
        i = i + 1
    s := jpg_huff_decode(st, dc_h)
    diff := jpg_extend(jpg_bits(st, s), s)
    dc_pred = dc_pred + diff
    ptr_write(blk, dc_pred * ptr_read(qt))
    k := 1
    while k < 64:
        rs := jpg_huff_decode(st, ac_h)
        if st.err == 1:
            break
        r := rs >> 4
        s2 := rs & 15
        if s2 == 0:
            if r == 15:
                k = k + 16
            else:
                break
        else:
            k = k + r
            if k >= 64:
                break
            val := jpg_extend(jpg_bits(st, s2), s2)
            zi := jpg_zz(k)
            ptr_write(ptr_add(blk, zi * 8), val * ptr_read(ptr_add(qt, zi * 8)))
            k = k + 1
    jpg_idct_1d(blk, 8, 0)
    jpg_idct_1d(blk, 8, 1)

fn jpg_prog_dc_first(&st: JpgState, &dc_h: JpgHuff, &dc_pred: int, blk: ptr, al: int):
    s := jpg_huff_decode(st, dc_h)
    diff := jpg_extend(jpg_bits(st, s), s)
    dc_pred = dc_pred + diff
    ptr_write(blk, dc_pred << al)

fn jpg_prog_dc_refine(&st: JpgState, blk: ptr, al: int):
    b := jpg_bits(st, 1)
    if b == 1:
        ptr_write(blk, ptr_read(blk) | (1 << al))

fn jpg_prog_ac_first(&st: JpgState, &ac_h: JpgHuff, blk: ptr, ss: int, se: int, al: int, &eobrun: int):
    if eobrun > 0:
        eobrun = eobrun - 1
        return
    k := ss
    while k <= se:
        rs := jpg_huff_decode(st, ac_h)
        if st.err == 1:
            break
        r := rs >> 4
        s2 := rs & 15
        if s2 == 0:
            if r == 15:
                k = k + 16
            else:
                eobrun = (1 << r)
                if r > 0:
                    eobrun = eobrun + jpg_bits(st, r)
                eobrun = eobrun - 1
                break
        else:
            k = k + r
            if k > se:
                break
            val := jpg_extend(jpg_bits(st, s2), s2)
            zi := jpg_zz(k)
            ptr_write(ptr_add(blk, zi * 8), val << al)
            k = k + 1

fn jpg_prog_ac_refine(&st: JpgState, &ac_h: JpgHuff, blk: ptr, ss: int, se: int, al: int, &eobrun: int):
    p1 := 1 << al
    m1 := -p1
    k := ss
    if eobrun == 0:
        while k <= se:
            rs := jpg_huff_decode(st, ac_h)
            if st.err == 1:
                break
            r := rs >> 4
            s2 := rs & 15
            nz_val := 0
            if s2 != 0:
                if jpg_bits(st, 1) == 1:
                    nz_val = p1
                else:
                    nz_val = m1
            elif r != 15:
                eobrun = (1 << r)
                if r > 0:
                    eobrun = eobrun + jpg_bits(st, r)
                break
            while k <= se:
                zi := jpg_zz(k)
                cur := ptr_read(ptr_add(blk, zi * 8))
                if cur != 0:
                    if jpg_bits(st, 1) == 1:
                        if cur > 0:
                            ptr_write(ptr_add(blk, zi * 8), cur + p1)
                        else:
                            ptr_write(ptr_add(blk, zi * 8), cur + m1)
                else:
                    if r == 0:
                        break
                    r = r - 1
                k = k + 1
            if s2 != 0 and k <= se:
                zi := jpg_zz(k)
                ptr_write(ptr_add(blk, zi * 8), nz_val)
            k = k + 1
    if eobrun > 0:
        while k <= se:
            zi := jpg_zz(k)
            cur := ptr_read(ptr_add(blk, zi * 8))
            if cur != 0:
                if jpg_bits(st, 1) == 1:
                    if cur > 0:
                        ptr_write(ptr_add(blk, zi * 8), cur + p1)
                    else:
                        ptr_write(ptr_add(blk, zi * 8), cur + m1)
            k = k + 1
        eobrun = eobrun - 1

fn jpg_exif_orient_offset(exif: string) -> int:
    n := string_length(exif)
    if n < 10:
        return -1
    b0 := byte_at(exif, 0)
    b1 := byte_at(exif, 1)
    le := 0
    if b0 == 73 and b1 == 73:
        le = 1
    elif b0 == 77 and b1 == 77:
        le = 0
    else:
        return -1
    ifd_off := 0
    if le == 1:
        ifd_off = img_u32le(exif, 4)
    else:
        ifd_off = img_u32be(exif, 4)
    if ifd_off < 8 or ifd_off + 2 > n:
        return -1
    cnt := 0
    if le == 1:
        cnt = img_u16le(exif, ifd_off)
    else:
        cnt = img_u16be(exif, ifd_off)
    ei := 0
    while ei < cnt:
        eo := ifd_off + 2 + ei * 12
        if eo + 12 > n:
            break
        tag := 0
        if le == 1:
            tag = img_u16le(exif, eo)
        else:
            tag = img_u16be(exif, eo)
        if tag == 274:
            return eo + 8
        ei = ei + 1
    return -1

fn jpg_read_exif_orient(exif: string) -> int:
    voff := jpg_exif_orient_offset(exif)
    if voff < 0 or voff + 2 > string_length(exif):
        return 1
    if byte_at(exif, 0) == 73:
        return img_u16le(exif, voff)
    return img_u16be(exif, voff)

fn jpg_patch_exif_orient1(exif: string) -> string:
    voff := jpg_exif_orient_offset(exif)
    n := string_length(exif)
    if voff < 0 or voff + 2 > n:
        return exif
    buf := mem_alloc(n)
    i := 0
    while i < n:
        ptr_write_u8(ptr_add(buf, i), byte_at(exif, i))
        i = i + 1
    if byte_at(exif, 0) == 73:
        ptr_write_u8(ptr_add(buf, voff), 1)
        ptr_write_u8(ptr_add(buf, voff + 1), 0)
    else:
        ptr_write_u8(ptr_add(buf, voff), 0)
        ptr_write_u8(ptr_add(buf, voff + 1), 1)
    out := str_from_parts(buf, n)
    mem_free(buf)
    return out

fn dec_jpg_bytes(data: string) -> RawImage:
    n := string_length(data)
    if n < 12 or byte_at(data, 0) != 255 or byte_at(data, 1) != 216:
        return img_fail("not a jpeg")
    qts := mem_alloc(4 * 64 * 8)
    dc_huffs := vector[JpgHuff]()
    ac_huffs := vector[JpgHuff]()
    i := 0
    while i < 4:
        list_push(dc_huffs, JpgHuff())
        list_push(ac_huffs, JpgHuff())
        i = i + 1
    comps := vector[JpgComp]()
    w := 0
    h := 0
    ncomp := 0
    is_prog := 0
    restart_int := 0
    sos_pos := -1
    first_sos_hdr := -1
    adobe_tf := -1
    exif_bytes := ""
    xmp_bytes := ""
    icc_chunks := vector[string]()
    icci := 0
    while icci < 16:
        list_push(icc_chunks, "")
        icci = icci + 1
    icc_total := 0
    pos := 2
    while pos + 1 < n:
        if byte_at(data, pos) != 255:
            pos = pos + 1
            continue
        while pos < n and byte_at(data, pos) == 255:
            pos = pos + 1
        if pos >= n:
            break
        marker := byte_at(data, pos)
        pos = pos + 1
        if marker == 217:
            break
        if marker == 0 or (marker >= 208 and marker <= 215):
            continue
        if pos + 2 > n:
            break
        seglen := img_u16be(data, pos)
        seg_end := pos + seglen
        if seg_end > n:
            seg_end = n
        p := pos + 2
        if marker == 219:
            // DQT
            while p + 65 <= seg_end:
                pq_tq := byte_at(data, p)
                p = p + 1
                prec := pq_tq >> 4
                tid := pq_tq & 15
                if tid < 4:
                    qi := 0
                    while qi < 64:
                        qv := 0
                        if prec == 0:
                            qv = byte_at(data, p)
                            p = p + 1
                        else:
                            qv = img_u16be(data, p)
                            p = p + 2
                        ptr_write(ptr_add(qts, (tid * 64 + jpg_zz(qi)) * 8), qv)
                        qi = qi + 1
                else:
                    p = seg_end
        elif marker == 192 or marker == 194:
            // SOF0 baseline or SOF2 progressive
            if marker == 194:
                is_prog = 1
            h = img_u16be(data, p + 1)
            w = img_u16be(data, p + 3)
            ncomp = byte_at(data, p + 5)
            cp := p + 6
            ci := 0
            while ci < ncomp and cp + 3 <= seg_end:
                c := JpgComp()
                c.id = byte_at(data, cp)
                hv := byte_at(data, cp + 1)
                c.hsamp = hv >> 4
                c.vsamp = hv & 15
                c.qt_id = byte_at(data, cp + 2)
                list_push(comps, c)
                cp = cp + 3
                ci = ci + 1
        elif marker == 196:
            // DHT
            while p + 17 <= seg_end:
                tc_th := byte_at(data, p)
                p = p + 1
                tc := tc_th >> 4
                th := tc_th & 15
                bits := vector[int]()
                list_push(bits, 0)
                tot := 0
                li := 0
                while li < 16:
                    cnt := byte_at(data, p + li)
                    list_push(bits, cnt)
                    tot = tot + cnt
                    li = li + 1
                p = p + 16
                vals := vector[int]()
                vi := 0
                while vi < tot and p < seg_end:
                    list_push(vals, byte_at(data, p))
                    p = p + 1
                    vi = vi + 1
                if th < 4:
                    if tc == 0:
                        dc_huffs[(th)] = jpg_build_huff(bits, vals)
                    else:
                        ac_huffs[(th)] = jpg_build_huff(bits, vals)
        elif marker == 221:
            if p + 2 <= seg_end:
                restart_int = img_u16be(data, p)
        elif marker == 225:
            // APP1: EXIF or XMP
            if p + 6 <= seg_end and img_tag4(data, p) == "Exif" and byte_at(data, p + 4) == 0 and byte_at(data, p + 5) == 0:
                if exif_bytes == "":
                    exif_bytes = substring(data, p + 6, seg_end - (p + 6))
            elif p + 29 <= seg_end and substring(data, p, 28) == "http://ns.adobe.com/xap/1.0/" and byte_at(data, p + 28) == 0:
                if xmp_bytes == "":
                    xmp_bytes = substring(data, p + 29, seg_end - (p + 29))
        elif marker == 226:
            // APP2: ICC_PROFILE\0 seq total
            if p + 14 <= seg_end and substring(data, p, 11) == "ICC_PROFILE" and byte_at(data, p + 11) == 0:
                seq_no := byte_at(data, p + 12)
                tot_no := byte_at(data, p + 13)
                if seq_no >= 1 and seq_no <= 16 and tot_no >= 1 and tot_no <= 16:
                    icc_chunks[(seq_no - 1)] = substring(data, p + 14, seg_end - (p + 14))
                    if tot_no > icc_total:
                        icc_total = tot_no
        elif marker == 238:
            // APP14: Adobe color transform
            if p + 12 <= seg_end and img_tag4(data, p) == "Adob" and byte_at(data, p + 4) == 101:
                adobe_tf = byte_at(data, p + 11)
        elif marker == 218:
            // SOS
            ns := byte_at(data, p)
            sp := p + 1
            si := 0
            while si < ns and sp + 2 <= seg_end:
                cid := byte_at(data, sp)
                da := byte_at(data, sp + 1)
                ci := 0
                while ci < list_size(comps):
                    if comps[(ci)].id == cid:
                        comps[(ci)].dc_id = da >> 4
                        comps[(ci)].ac_id = da & 15
                    ci = ci + 1
                sp = sp + 2
                si = si + 1
            sos_pos = seg_end
            first_sos_hdr = p
            break
        pos = seg_end
    if w <= 0 or h <= 0 or ncomp <= 0 or sos_pos < 0:
        mem_free(qts)
        return img_fail("invalid jpeg headers")
    max_h := 1
    max_v := 1
    ci := 0
    while ci < list_size(comps):
        if comps[(ci)].hsamp > max_h:
            max_h = comps[(ci)].hsamp
        if comps[(ci)].vsamp > max_v:
            max_v = comps[(ci)].vsamp
        ci = ci + 1
    mcu_w := max_h * 8
    mcu_h := max_v * 8
    mcus_x := (w + mcu_w - 1) / mcu_w
    mcus_y := (h + mcu_h - 1) / mcu_h
    // Plane buffers for up to 4 components (padded to MCU grid)
    pw := mcus_x * mcu_w
    ph := mcus_y * mcu_h
    y_buf := mem_alloc(pw * ph)
    cb_buf := mem_alloc(pw * ph)
    cr_buf := mem_alloc(pw * ph)
    k_buf := null
    if ncomp >= 4:
        k_buf = mem_alloc(pw * ph)
    blk := mem_alloc(64 * 8)
    st := JpgState()
    st.data = data
    st.pos = sos_pos
    if is_prog == 1:
        comp_coefs := vector[ptr]()
        ci = 0
        while ci < list_size(comps):
            nb := mcus_x * comps[(ci)].hsamp * mcus_y * comps[(ci)].vsamp * 64
            cbuf := mem_alloc(nb * 8)
            bi0 := 0
            while bi0 < nb:
                ptr_write(ptr_add(cbuf, bi0 * 8), 0)
                bi0 = bi0 + 1
            list_push(comp_coefs, cbuf)
            ci = ci + 1
        // Re-run from first SOS header through all progressive scans until EOI
        spos := first_sos_hdr - 2
        in_sos := 1
        while spos < n:
            s_marker := 218
            if in_sos == 0:
                if byte_at(data, spos) != 255:
                    spos = spos + 1
                    continue
                while spos < n and byte_at(data, spos) == 255:
                    spos = spos + 1
                if spos >= n:
                    break
                s_marker = byte_at(data, spos)
                spos = spos + 1
                if s_marker == 217:
                    break
                if s_marker == 0 or (s_marker >= 208 and s_marker <= 215):
                    continue
            else:
                in_sos = 0
            if spos + 2 > n:
                break
            slen := img_u16be(data, spos)
            send := spos + slen
            if send > n:
                send = n
            sp0 := spos + 2
            if s_marker == 196:
                while sp0 + 17 <= send:
                    tc_th := byte_at(data, sp0)
                    sp0 = sp0 + 1
                    tc := tc_th >> 4
                    th := tc_th & 15
                    bits := vector[int]()
                    list_push(bits, 0)
                    tot := 0
                    li := 0
                    while li < 16:
                        cnt := byte_at(data, sp0 + li)
                        list_push(bits, cnt)
                        tot = tot + cnt
                        li = li + 1
                    sp0 = sp0 + 16
                    vals := vector[int]()
                    vi := 0
                    while vi < tot and sp0 < send:
                        list_push(vals, byte_at(data, sp0))
                        sp0 = sp0 + 1
                        vi = vi + 1
                    if th < 4:
                        if tc == 0:
                            dc_huffs[(th)] = jpg_build_huff(bits, vals)
                        else:
                            ac_huffs[(th)] = jpg_build_huff(bits, vals)
                spos = send
                continue
            elif s_marker == 221:
                if sp0 + 2 <= send:
                    restart_int = img_u16be(data, sp0)
                spos = send
                continue
            elif s_marker != 218:
                spos = send
                continue

            ns := byte_at(data, sp0)
            sp := sp0 + 1
            scan_cis := vector[int]()
            si := 0
            while si < ns and sp + 2 <= send:
                cid := byte_at(data, sp)
                da := byte_at(data, sp + 1)
                ci = 0
                while ci < list_size(comps):
                    if comps[(ci)].id == cid:
                        comps[(ci)].dc_id = da >> 4
                        comps[(ci)].ac_id = da & 15
                        list_push(scan_cis, ci)
                    ci = ci + 1
                sp = sp + 2
                si = si + 1
            ss := byte_at(data, sp)
            se := byte_at(data, sp + 1)
            ahal := byte_at(data, sp + 2)
            ah := ahal >> 4
            al := ahal & 15

            st.pos = send
            st.bitbuf = 0
            st.bitcnt = 0
            st.err = 0
            ci2 := 0
            while ci2 < list_size(comps):
                comps[(ci2)].dc_pred = 0
                ci2 = ci2 + 1
            eobrun := 0
            mcu_cnt := 0

            if list_size(scan_cis) == 1:
                sci := scan_cis[(0)]
                hs := comps[(sci)].hsamp
                vs := comps[(sci)].vsamp
                b_stride := mcus_x * hs
                bx_max := ((w * hs + max_h - 1) / max_h + 7) / 8
                by_max := ((h * vs + max_v - 1) / max_v + 7) / 8
                cbuf := comp_coefs[(sci)]
                dc_id := comps[(sci)].dc_id
                ac_id := comps[(sci)].ac_id
                dcp := 0
                by := 0
                while by < by_max and st.err == 0:
                    bx := 0
                    while bx < bx_max and st.err == 0:
                        if restart_int > 0 and mcu_cnt > 0 and (mcu_cnt % restart_int) == 0:
                            st.bitbuf = 0
                            st.bitcnt = 0
                            dcp = 0
                            eobrun = 0
                        cblk := ptr_add(cbuf, (by * b_stride + bx) * 64 * 8)
                        if ss == 0:
                            if ah == 0:
                                jpg_prog_dc_first(st, dc_huffs[(dc_id)], dcp, cblk, al)
                            else:
                                jpg_prog_dc_refine(st, cblk, al)
                        else:
                            if ah == 0:
                                jpg_prog_ac_first(st, ac_huffs[(ac_id)], cblk, ss, se, al, eobrun)
                            else:
                                jpg_prog_ac_refine(st, ac_huffs[(ac_id)], cblk, ss, se, al, eobrun)
                        mcu_cnt = mcu_cnt + 1
                        bx = bx + 1
                    by = by + 1
            else:
                my := 0
                while my < mcus_y and st.err == 0:
                    mx := 0
                    while mx < mcus_x and st.err == 0:
                        if restart_int > 0 and mcu_cnt > 0 and (mcu_cnt % restart_int) == 0:
                            st.bitbuf = 0
                            st.bitcnt = 0
                            eobrun = 0
                            ci2 = 0
                            while ci2 < list_size(comps):
                                comps[(ci2)].dc_pred = 0
                                ci2 = ci2 + 1
                        si2 := 0
                        while si2 < list_size(scan_cis) and st.err == 0:
                            sci := scan_cis[(si2)]
                            hs := comps[(sci)].hsamp
                            vs := comps[(sci)].vsamp
                            b_stride := mcus_x * hs
                            cbuf := comp_coefs[(sci)]
                            dc_id := comps[(sci)].dc_id
                            ac_id := comps[(sci)].ac_id
                            dcp := comps[(sci)].dc_pred
                            by := 0
                            while by < vs:
                                bx := 0
                                while bx < hs:
                                    cblk := ptr_add(cbuf, ((my * vs + by) * b_stride + mx * hs + bx) * 64 * 8)
                                    if ss == 0:
                                        if ah == 0:
                                            jpg_prog_dc_first(st, dc_huffs[(dc_id)], dcp, cblk, al)
                                        else:
                                            jpg_prog_dc_refine(st, cblk, al)
                                    else:
                                        if ah == 0:
                                            jpg_prog_ac_first(st, ac_huffs[(ac_id)], cblk, ss, se, al, eobrun)
                                        else:
                                            jpg_prog_ac_refine(st, ac_huffs[(ac_id)], cblk, ss, se, al, eobrun)
                                    bx = bx + 1
                                by = by + 1
                            comps[(sci)].dc_pred = dcp
                            si2 = si2 + 1
                        mcu_cnt = mcu_cnt + 1
                        mx = mx + 1
                    my = my + 1
            // Scan forward from st.pos to next marker
            spos = st.pos
            while spos + 1 < n:
                if byte_at(data, spos) == 255:
                    mk := byte_at(data, spos + 1)
                    if mk != 0 and (mk < 208 or mk > 215):
                        break
                    spos = spos + 2
                else:
                    spos = spos + 1

        // Dequantize + IDCT all blocks into y_buf / cb_buf / cr_buf / k_buf
        my := 0
        while my < mcus_y:
            mx := 0
            while mx < mcus_x:
                ci = 0
                while ci < list_size(comps):
                    hs := comps[(ci)].hsamp
                    vs := comps[(ci)].vsamp
                    qt := ptr_add(qts, comps[(ci)].qt_id * 64 * 8)
                    b_stride := mcus_x * hs
                    cbuf := comp_coefs[(ci)]
                    sx_scale := max_h / hs
                    sy_scale := max_v / vs
                    by := 0
                    while by < vs:
                        bx := 0
                        while bx < hs:
                            cblk := ptr_add(cbuf, ((my * vs + by) * b_stride + mx * hs + bx) * 64 * 8)
                            k := 0
                            while k < 64:
                                ptr_write(ptr_add(blk, k * 8), ptr_read(ptr_add(cblk, k * 8)) * ptr_read(ptr_add(qt, k * 8)))
                                k = k + 1
                            jpg_idct_1d(blk, 8, 0)
                            jpg_idct_1d(blk, 8, 1)
                            py := 0
                            while py < 8:
                                px := 0
                                while px < 8:
                                    sample := ptr_read(ptr_add(blk, (py * 8 + px) * 8))
                                    dy := 0
                                    while dy < sy_scale:
                                        dx := 0
                                        while dx < sx_scale:
                                            gy := my * mcu_h + (by * 8 + py) * sy_scale + dy
                                            gx := mx * mcu_w + (bx * 8 + px) * sx_scale + dx
                                            if ci == 0:
                                                ptr_write_u8(ptr_add(y_buf, gy * pw + gx), sample)
                                            elif ci == 1:
                                                ptr_write_u8(ptr_add(cb_buf, gy * pw + gx), sample)
                                            elif ci == 2:
                                                ptr_write_u8(ptr_add(cr_buf, gy * pw + gx), sample)
                                            elif ci == 3 and k_buf != null:
                                                ptr_write_u8(ptr_add(k_buf, gy * pw + gx), sample)
                                            dx = dx + 1
                                        dy = dy + 1
                                    px = px + 1
                                py = py + 1
                            bx = bx + 1
                        by = by + 1
                    ci = ci + 1
                mx = mx + 1
            my = my + 1
        ci = 0
        while ci < list_size(comp_coefs):
            mem_free(comp_coefs[(ci)])
            ci = ci + 1
    else:
        mcu_cnt := 0
        my := 0
        while my < mcus_y and st.err == 0:
            mx := 0
            while mx < mcus_x and st.err == 0:
                if restart_int > 0 and mcu_cnt > 0 and (mcu_cnt % restart_int) == 0:
                    st.bitbuf = 0
                    st.bitcnt = 0
                    ci2 := 0
                    while ci2 < list_size(comps):
                        comps[(ci2)].dc_pred = 0
                        ci2 = ci2 + 1
                ci = 0
                while ci < list_size(comps) and st.err == 0:
                    hs := comps[(ci)].hsamp
                    vs := comps[(ci)].vsamp
                    qt := ptr_add(qts, comps[(ci)].qt_id * 64 * 8)
                    dc_id := comps[(ci)].dc_id
                    ac_id := comps[(ci)].ac_id
                    dcp := comps[(ci)].dc_pred
                    by := 0
                    while by < vs:
                        bx := 0
                        while bx < hs:
                            jpg_decode_block(st, dc_huffs[(dc_id)], ac_huffs[(ac_id)], qt, dcp, blk)
                            sx_scale := max_h / hs
                            sy_scale := max_v / vs
                            py := 0
                            while py < 8:
                                px := 0
                                while px < 8:
                                    sample := ptr_read(ptr_add(blk, (py * 8 + px) * 8))
                                    dy := 0
                                    while dy < sy_scale:
                                        dx := 0
                                        while dx < sx_scale:
                                            gy := my * mcu_h + (by * 8 + py) * sy_scale + dy
                                            gx := mx * mcu_w + (bx * 8 + px) * sx_scale + dx
                                            if ci == 0:
                                                ptr_write_u8(ptr_add(y_buf, gy * pw + gx), sample)
                                            elif ci == 1:
                                                ptr_write_u8(ptr_add(cb_buf, gy * pw + gx), sample)
                                            elif ci == 2:
                                                ptr_write_u8(ptr_add(cr_buf, gy * pw + gx), sample)
                                            elif ci == 3 and k_buf != null:
                                                ptr_write_u8(ptr_add(k_buf, gy * pw + gx), sample)
                                            dx = dx + 1
                                        dy = dy + 1
                                    px = px + 1
                                py = py + 1
                            bx = bx + 1
                        by = by + 1
                    comps[(ci)].dc_pred = dcp
                    ci = ci + 1
                mcu_cnt = mcu_cnt + 1
                mx = mx + 1
            my = my + 1
    rgba := mem_alloc(w * h * 4)
    y := 0
    while y < h:
        yr := ptr_add(y_buf, y * pw)
        cbr := ptr_add(cb_buf, y * pw)
        crr := ptr_add(cr_buf, y * pw)
        kr := null
        if k_buf != null:
            kr = ptr_add(k_buf, y * pw)
        dr := ptr_add(rgba, y * w * 4)
        x := 0
        while x < w:
            yy := ptr_read_u8(ptr_add(yr, x))
            if ncomp == 1:
                img_px(dr, x, yy, yy, yy, 255)
            elif ncomp >= 4 and kr != null:
                kv := ptr_read_u8(ptr_add(kr, x))
                c_inv := yy
                m_inv := ptr_read_u8(ptr_add(cbr, x))
                y_inv := ptr_read_u8(ptr_add(crr, x))
                if adobe_tf != 0:
                    cb4 := m_inv - 128
                    cr4 := y_inv - 128
                    c_inv = img_clamp8(yy + ((cr4 * 1436) >> 10))
                    m_inv = img_clamp8(yy - ((cb4 * 352 + cr4 * 731) >> 10))
                    y_inv = img_clamp8(yy + ((cb4 * 1815) >> 10))
                img_px(dr, x, (c_inv * kv) / 255, (m_inv * kv) / 255, (y_inv * kv) / 255, 255)
            else:
                cb := ptr_read_u8(ptr_add(cbr, x)) - 128
                cr := ptr_read_u8(ptr_add(crr, x)) - 128
                img_px(dr, x, img_clamp8(yy + ((cr * 1436) >> 10)), img_clamp8(yy - ((cb * 352 + cr * 731) >> 10)), img_clamp8(yy + ((cb * 1815) >> 10)), 255)
            x = x + 1
        y = y + 1
    mem_free(blk)
    mem_free(y_buf)
    mem_free(cb_buf)
    mem_free(cr_buf)
    if k_buf != null:
        mem_free(k_buf)
    mem_free(qts)
    iccp_bytes := ""
    if icc_total > 0:
        ici := 0
        while ici < icc_total:
            iccp_bytes = iccp_bytes + icc_chunks[(ici)]
            ici = ici + 1
    orient := jpg_read_exif_orient(exif_bytes)
    if orient > 1 and orient <= 8:
        exif_bytes = jpg_patch_exif_orient1(exif_bytes)
    res := RawImage()
    res.ok = 1
    res.width = w
    res.height = h
    res.has_alpha = 0
    res.rgba = rgba
    res.exif_bytes = exif_bytes
    res.iccp_bytes = iccp_bytes
    res.xmp_bytes = xmp_bytes
    if orient > 1 and orient <= 8:
        return img_apply_orientation(res, orient)
    return res
