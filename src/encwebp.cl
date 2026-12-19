// Pure-Cluster WebP Encoder (VP8L Lossless with SubtractGreen + LZ77 + Canonical Huffman).

import "src/image.cl"
import "src/vp8_common.cl"
import "src/encvp8.cl"

model Vp8lBw:
    buf: ByteBuf := ByteBuf()
    bitbuf: int := 0
    bitcnt: int := 0

fn vp8l_bw_new(cap: int) -> Vp8lBw:
    bw := Vp8lBw()
    bw.buf = bb_new(cap)
    return bw

fn vp8l_put(&bw: Vp8lBw, val: int, nbits: int):
    if nbits <= 0:
        return
    bw.bitbuf = bw.bitbuf | ((val & ((1 << nbits) - 1)) << bw.bitcnt)
    bw.bitcnt = bw.bitcnt + nbits
    while bw.bitcnt >= 8:
        bb_push(bw.buf, bw.bitbuf & 255)
        bw.bitbuf = bw.bitbuf >> 8
        bw.bitcnt = bw.bitcnt - 8

fn vp8l_flush(&bw: Vp8lBw):
    if bw.bitcnt > 0:
        bb_push(bw.buf, bw.bitbuf & 255)
        bw.bitbuf = 0
        bw.bitcnt = 0

fn vp8l_rev_bits(code: int, nbits: int) -> int:
    r := 0
    i := 0
    c := code
    while i < nbits:
        r = (r << 1) | (c & 1)
        c = c >> 1
        i = i + 1
    return r

// Build length-limited (max_bits <= 15) canonical Huffman code lengths from freqs[0..nsym-1].
// Stores lengths into lens_p (nsym * 8) and reversed codes into codes_p (nsym * 8).
fn vp8l_build_huff(freqs_p: ptr, nsym: int, max_bits: int, lens_p: ptr, codes_p: ptr):
    i := 0
    while i < nsym:
        ptr_write(ptr_add(lens_p, i * 8), 0)
        ptr_write(ptr_add(codes_p, i * 8), 0)
        i = i + 1
    // Collect active symbols
    syms := mem_alloc(nsym * 8)
    s_freq := mem_alloc(nsym * 8)
    nact := 0
    i = 0
    while i < nsym:
        f := ptr_read(ptr_add(freqs_p, i * 8))
        if f > 0:
            ptr_write(ptr_add(syms, nact * 8), i)
            ptr_write(ptr_add(s_freq, nact * 8), f)
            nact = nact + 1
        i = i + 1
    if nact == 0:
        mem_free(syms)
        mem_free(s_freq)
        return
    if nact == 1:
        s0 := ptr_read(syms)
        ptr_write(ptr_add(lens_p, s0 * 8), -1)
        ptr_write(ptr_add(codes_p, s0 * 8), 0)
        mem_free(syms)
        mem_free(s_freq)
        return
    if nact == 2:
        s0 := ptr_read(syms)
        s1 := ptr_read(ptr_add(syms, 8))
        if s0 > s1:
            tmp_s := s0
            s0 = s1
            s1 = tmp_s
        ptr_write(ptr_add(lens_p, s0 * 8), 1)
        ptr_write(ptr_add(codes_p, s0 * 8), 0)
        ptr_write(ptr_add(lens_p, s1 * 8), 1)
        ptr_write(ptr_add(codes_p, s1 * 8), 1)
        mem_free(syms)
        mem_free(s_freq)
        return
    // Sort active symbols by ascending frequency
    i = 1
    while i < nact:
        ks := ptr_read(ptr_add(syms, i * 8))
        kf := ptr_read(ptr_add(s_freq, i * 8))
        j := i - 1
        while j >= 0 and ptr_read(ptr_add(s_freq, j * 8)) > kf:
            ptr_write(ptr_add(syms, (j + 1) * 8), ptr_read(ptr_add(syms, j * 8)))
            ptr_write(ptr_add(s_freq, (j + 1) * 8), ptr_read(ptr_add(s_freq, j * 8)))
            j = j - 1
        ptr_write(ptr_add(syms, (j + 1) * 8), ks)
        ptr_write(ptr_add(s_freq, (j + 1) * 8), kf)
        i = i + 1
    // Build Huffman tree (2 * nact nodes)
    m := nact * 2
    wt := mem_alloc(m * 8)
    parent := mem_alloc(m * 8)
    depth := mem_alloc(m * 8)
    i = 0
    while i < nact:
        ptr_write(ptr_add(wt, i * 8), ptr_read(ptr_add(s_freq, i * 8)))
        ptr_write(ptr_add(parent, i * 8), -1)
        ptr_write(ptr_add(depth, i * 8), 0)
        i = i + 1
    leaf_i := 0
    int_i := nact
    next_node := nact
    while next_node < m - 1:
        c1 := -1
        c2 := -1
        k := 0
        while k < 2:
            pick := -1
            if leaf_i < nact and int_i < next_node:
                if ptr_read(ptr_add(wt, leaf_i * 8)) <= ptr_read(ptr_add(wt, int_i * 8)):
                    pick = leaf_i
                    leaf_i = leaf_i + 1
                else:
                    pick = int_i
                    int_i = int_i + 1
            elif leaf_i < nact:
                pick = leaf_i
                leaf_i = leaf_i + 1
            else:
                pick = int_i
                int_i = int_i + 1
            if k == 0:
                c1 = pick
            else:
                c2 = pick
            k = k + 1
        ptr_write(ptr_add(wt, next_node * 8), ptr_read(ptr_add(wt, c1 * 8)) + ptr_read(ptr_add(wt, c2 * 8)))
        ptr_write(ptr_add(parent, next_node * 8), -1)
        ptr_write(ptr_add(parent, c1 * 8), next_node)
        ptr_write(ptr_add(parent, c2 * 8), next_node)
        next_node = next_node + 1
    // Compute depths top-down
    ptr_write(ptr_add(depth, (m - 2) * 8), 0)
    i = m - 3
    while i >= 0:
        par := ptr_read(ptr_add(parent, i * 8))
        ptr_write(ptr_add(depth, i * 8), ptr_read(ptr_add(depth, par * 8)) + 1)
        i = i - 1
    // Clamp depths to max_bits and fix Kraft sum
    bl_count := mem_alloc((max_bits + 2) * 8)
    i = 0
    while i <= max_bits + 1:
        ptr_write(ptr_add(bl_count, i * 8), 0)
        i = i + 1
    overflow := 0
    i = 0
    while i < nact:
        d := ptr_read(ptr_add(depth, i * 8))
        if d > max_bits:
            d = max_bits
            ptr_write(ptr_add(depth, i * 8), d)
            overflow = 1
        ptr_write(ptr_add(bl_count, d * 8), ptr_read(ptr_add(bl_count, d * 8)) + 1)
        i = i + 1
    if overflow == 1:
        // Floor rare frequencies relative to max_f so Huffman tree depth <= max_bits (F_{max_bits+2} guarantee)
        max_f := ptr_read(ptr_add(s_freq, (nact - 1) * 8))
        floor_f := max_f / 64
        if max_bits <= 7:
            floor_f = max_f / 16
        if floor_f < 2:
            floor_f = 2
        i = 0
        while i < nact:
            if ptr_read(ptr_add(s_freq, i * 8)) < floor_f:
                ptr_write(ptr_add(s_freq, i * 8), floor_f)
            i = i + 1
        i = 0
        while i <= max_bits + 1:
            ptr_write(ptr_add(bl_count, i * 8), 0)
            i = i + 1
        i = 0
        while i < nact:
            ptr_write(ptr_add(wt, i * 8), ptr_read(ptr_add(s_freq, i * 8)))
            ptr_write(ptr_add(parent, i * 8), -1)
            ptr_write(ptr_add(depth, i * 8), 0)
            i = i + 1
        leaf_i = 0
        int_i = nact
        next_node = nact
        while next_node < m - 1:
            c1 := -1
            c2 := -1
            k := 0
            while k < 2:
                pick := -1
                if leaf_i < nact and int_i < next_node:
                    if ptr_read(ptr_add(wt, leaf_i * 8)) <= ptr_read(ptr_add(wt, int_i * 8)):
                        pick = leaf_i
                        leaf_i = leaf_i + 1
                    else:
                        pick = int_i
                        int_i = int_i + 1
                elif leaf_i < nact:
                    pick = leaf_i
                    leaf_i = leaf_i + 1
                else:
                    pick = int_i
                    int_i = int_i + 1
                if k == 0:
                    c1 = pick
                else:
                    c2 = pick
                k = k + 1
            ptr_write(ptr_add(wt, next_node * 8), ptr_read(ptr_add(wt, c1 * 8)) + ptr_read(ptr_add(wt, c2 * 8)))
            ptr_write(ptr_add(parent, next_node * 8), -1)
            ptr_write(ptr_add(parent, c1 * 8), next_node)
            ptr_write(ptr_add(parent, c2 * 8), next_node)
            next_node = next_node + 1
        ptr_write(ptr_add(depth, (m - 2) * 8), 0)
        i = m - 3
        while i >= 0:
            par := ptr_read(ptr_add(parent, i * 8))
            ptr_write(ptr_add(depth, i * 8), ptr_read(ptr_add(depth, par * 8)) + 1)
            i = i - 1
        i = 0
        while i < nact:
            d := ptr_read(ptr_add(depth, i * 8))
            if d > max_bits:
                d = max_bits
                ptr_write(ptr_add(depth, i * 8), d)
            ptr_write(ptr_add(bl_count, d * 8), ptr_read(ptr_add(bl_count, d * 8)) + 1)
            i = i + 1
    i = 0
    while i < nact:
        sym := ptr_read(ptr_add(syms, i * 8))
        ptr_write(ptr_add(lens_p, sym * 8), ptr_read(ptr_add(depth, i * 8)))
        i = i + 1
    // Assign canonical codes
    next_code := mem_alloc((max_bits + 2) * 8)
    code := 0
    ptr_write(next_code, 0)
    b := 1
    while b <= max_bits:
        code = (code + ptr_read(ptr_add(bl_count, (b - 1) * 8))) << 1
        ptr_write(ptr_add(next_code, b * 8), code)
        b = b + 1
    i = 0
    while i < nsym:
        ln := ptr_read(ptr_add(lens_p, i * 8))
        if ln > 0:
            c := ptr_read(ptr_add(next_code, ln * 8))
            ptr_write(ptr_add(next_code, ln * 8), c + 1)
            ptr_write(ptr_add(codes_p, i * 8), vp8l_rev_bits(c, ln))
        i = i + 1
    mem_free(next_code)
    mem_free(bl_count)
    mem_free(wt)
    mem_free(parent)
    mem_free(depth)
    mem_free(syms)
    mem_free(s_freq)

fn vp8l_write_tree(&bw: Vp8lBw, lens_p: ptr, nsym: int):
    // Count used symbols
    used := 0
    s0 := 0
    s1 := 0
    i := 0
    while i < nsym:
        if ptr_read(ptr_add(lens_p, i * 8)) != 0:
            if used == 0:
                s0 = i
            elif used == 1:
                s1 = i
            used = used + 1
        i = i + 1
    if used == 0:
        vp8l_put(bw, 1, 1)
        vp8l_put(bw, 0, 1)
        vp8l_put(bw, 0, 1)
        vp8l_put(bw, 0, 1)
        return
    if used <= 2 and s0 < 256 and (used == 1 or s1 < 256):
        vp8l_put(bw, 1, 1)
        vp8l_put(bw, used - 1, 1)
        is_8 := 0
        if s0 > 1:
            is_8 = 1
        vp8l_put(bw, is_8, 1)
        if is_8 == 1:
            vp8l_put(bw, s0, 8)
        else:
            vp8l_put(bw, s0, 1)
        if used == 2:
            vp8l_put(bw, s1, 8)
        return
    // Normal prefix code
    vp8l_put(bw, 0, 1)
    cl_order := [17, 18, 0, 1, 2, 3, 4, 5, 16, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15]
    // RLE-encode lens_p[0..nsym-1]
    rle_sym := mem_alloc((nsym + 8) * 8)
    rle_ext := mem_alloc((nsym + 8) * 8)
    rle_ebits := mem_alloc((nsym + 8) * 8)
    rle_n := 0
    cl_freqs := mem_alloc(19 * 8)
    i = 0
    while i < 19:
        ptr_write(ptr_add(cl_freqs, i * 8), 0)
        i = i + 1
    i = 0
    while i < nsym:
        l := ptr_read(ptr_add(lens_p, i * 8))
        if l == 0:
            run := 1
            while i + run < nsym and ptr_read(ptr_add(lens_p, (i + run) * 8)) == 0 and run < 138:
                run = run + 1
            if run >= 11:
                ptr_write(ptr_add(rle_sym, rle_n * 8), 18)
                ptr_write(ptr_add(rle_ext, rle_n * 8), run - 11)
                ptr_write(ptr_add(rle_ebits, rle_n * 8), 7)
                ptr_write(ptr_add(cl_freqs, 18 * 8), ptr_read(ptr_add(cl_freqs, 18 * 8)) + 1)
                rle_n = rle_n + 1
                i = i + run
            elif run >= 3:
                ptr_write(ptr_add(rle_sym, rle_n * 8), 17)
                ptr_write(ptr_add(rle_ext, rle_n * 8), run - 3)
                ptr_write(ptr_add(rle_ebits, rle_n * 8), 3)
                ptr_write(ptr_add(cl_freqs, 17 * 8), ptr_read(ptr_add(cl_freqs, 17 * 8)) + 1)
                rle_n = rle_n + 1
                i = i + run
            else:
                ptr_write(ptr_add(rle_sym, rle_n * 8), 0)
                ptr_write(ptr_add(rle_ext, rle_n * 8), 0)
                ptr_write(ptr_add(rle_ebits, rle_n * 8), 0)
                ptr_write(ptr_add(cl_freqs, 0), ptr_read(cl_freqs) + 1)
                rle_n = rle_n + 1
                i = i + 1
        else:
            ptr_write(ptr_add(rle_sym, rle_n * 8), l)
            ptr_write(ptr_add(rle_ext, rle_n * 8), 0)
            ptr_write(ptr_add(rle_ebits, rle_n * 8), 0)
            ptr_write(ptr_add(cl_freqs, l * 8), ptr_read(ptr_add(cl_freqs, l * 8)) + 1)
            rle_n = rle_n + 1
            i = i + 1
    cl_lens := mem_alloc(19 * 8)
    cl_codes := mem_alloc(19 * 8)
    vp8l_build_huff(cl_freqs, 19, 7, cl_lens, cl_codes)
    num_cl := 19
    while num_cl > 4 and ptr_read(ptr_add(cl_lens, cl_order[(num_cl - 1)] * 8)) == 0:
        num_cl = num_cl - 1
    vp8l_put(bw, num_cl - 4, 4)
    i = 0
    while i < num_cl:
        clv := ptr_read(ptr_add(cl_lens, cl_order[(i)] * 8))
        if clv < 0:
            clv = 1
        vp8l_put(bw, clv, 3)
        i = i + 1
    vp8l_put(bw, 0, 1) // use_max_symbol = 0
    i = 0
    while i < rle_n:
        sym := ptr_read(ptr_add(rle_sym, i * 8))
        ln := ptr_read(ptr_add(cl_lens, sym * 8))
        cd := ptr_read(ptr_add(cl_codes, sym * 8))
        vp8l_put(bw, cd, ln)
        eb := ptr_read(ptr_add(rle_ebits, i * 8))
        if eb > 0:
            vp8l_put(bw, ptr_read(ptr_add(rle_ext, i * 8)), eb)
        i = i + 1
    mem_free(cl_lens)
    mem_free(cl_codes)
    mem_free(cl_freqs)
    mem_free(rle_sym)
    mem_free(rle_ext)
    mem_free(rle_ebits)

fn vp8l_prefix_code(val: int, &sym_out: int, &ebits_out: int, &eval_out: int):
    if val <= 4:
        sym_out = val - 1
        ebits_out = 0
        eval_out = 0
        return
    v := val - 1
    // Find highest bit
    hb := 0
    t := v
    while t > 1:
        t = t >> 1
        hb = hb + 1
    eb := hb - 1
    hi2 := (v >> eb) & 1
    sym_out = 2 + 2 * (hb - 1) + hi2
    ebits_out = eb
    eval_out = v & ((1 << eb) - 1)

fn vp8l_dist_code(d: int, &sym_out: int, &ebits_out: int, &eval_out: int):
    // Simple 1D distance code (d + 120 in VP8L distance mapping for d >= 1)
    // Wait: VP8L distance codes 1..120 are 2D offsets; 1D scanline distance d maps to code d + 120!
    vp8l_prefix_code(d + 120, sym_out, ebits_out, eval_out)

fn vp8l_encode_image_data(&bw: Vp8lBw, px: ptr, npix: int, method: int, use_lz77: int, has_meta: int):
    tok_op := mem_alloc(npix * 8)
    tok_a := mem_alloc(npix * 8)
    tok_b := mem_alloc(npix * 8)
    ntok := 0

    hsz := 32768
    head := mem_alloc(hsz * 8)
    i := 0
    while i < hsz:
        ptr_write(ptr_add(head, i * 8), -1)
        i = i + 1
    win := 2048
    if method >= 4:
        win = 4096

    f_gl := mem_alloc(280 * 8)
    f_r := mem_alloc(256 * 8)
    f_b := mem_alloc(256 * 8)
    f_a := mem_alloc(256 * 8)
    f_d := mem_alloc(40 * 8)
    i = 0
    while i < 280:
        ptr_write(ptr_add(f_gl, i * 8), 0)
        i = i + 1
    i = 0
    while i < 256:
        ptr_write(ptr_add(f_r, i * 8), 0)
        ptr_write(ptr_add(f_b, i * 8), 0)
        ptr_write(ptr_add(f_a, i * 8), 0)
        i = i + 1
    i = 0
    while i < 40:
        ptr_write(ptr_add(f_d, i * 8), 0)
        i = i + 1

    p := 0
    while p < npix:
        best_len := 0
        best_dist := 0
        if use_lz77 == 1 and p + 2 < npix:
            p0 := ptr_read_i32(ptr_add(px, p * 4))
            p1 := ptr_read_i32(ptr_add(px, (p + 1) * 4))
            hv := ((p0 * 2654435761) ^ (p1 * 2246822519)) & (hsz - 1)
            cand := ptr_read(ptr_add(head, hv * 8))
            ptr_write(ptr_add(head, hv * 8), p)
            if cand >= 0 and p - cand <= win:
                ml := 0
                max_ml := npix - p
                if max_ml > 4096:
                    max_ml = 4096
                while ml < max_ml and ptr_read_i32(ptr_add(px, (cand + ml) * 4)) == ptr_read_i32(ptr_add(px, (p + ml) * 4)):
                    ml = ml + 1
                if ml >= 2:
                    best_len = ml
                    best_dist = p - cand
        if best_len >= 2:
            ptr_write(ptr_add(tok_op, ntok * 8), 1)
            ptr_write(ptr_add(tok_a, ntok * 8), best_len)
            ptr_write(ptr_add(tok_b, ntok * 8), best_dist)
            ntok = ntok + 1
            lsym := 0
            leb := 0
            lev := 0
            vp8l_prefix_code(best_len, lsym, leb, lev)
            gl_sym := 256 + lsym
            ptr_write(ptr_add(f_gl, gl_sym * 8), ptr_read(ptr_add(f_gl, gl_sym * 8)) + 1)
            dsym := 0
            deb := 0
            dev := 0
            vp8l_dist_code(best_dist, dsym, deb, dev)
            ptr_write(ptr_add(f_d, dsym * 8), ptr_read(ptr_add(f_d, dsym * 8)) + 1)
            p = p + best_len
        else:
            ptr_write(ptr_add(tok_op, ntok * 8), 0)
            ptr_write(ptr_add(tok_a, ntok * 8), p)
            ntok = ntok + 1
            o := p * 4
            r := ptr_read_u8(ptr_add(px, o))
            g := ptr_read_u8(ptr_add(px, o + 1))
            b := ptr_read_u8(ptr_add(px, o + 2))
            a := ptr_read_u8(ptr_add(px, o + 3))
            ptr_write(ptr_add(f_gl, g * 8), ptr_read(ptr_add(f_gl, g * 8)) + 1)
            ptr_write(ptr_add(f_r, r * 8), ptr_read(ptr_add(f_r, r * 8)) + 1)
            ptr_write(ptr_add(f_b, b * 8), ptr_read(ptr_add(f_b, b * 8)) + 1)
            ptr_write(ptr_add(f_a, a * 8), ptr_read(ptr_add(f_a, a * 8)) + 1)
            p = p + 1

    l_gl := mem_alloc(280 * 8)
    c_gl := mem_alloc(280 * 8)
    l_r := mem_alloc(256 * 8)
    c_r := mem_alloc(256 * 8)
    l_b := mem_alloc(256 * 8)
    c_b := mem_alloc(256 * 8)
    l_a := mem_alloc(256 * 8)
    c_a := mem_alloc(256 * 8)
    l_d := mem_alloc(40 * 8)
    c_d := mem_alloc(40 * 8)
    vp8l_build_huff(f_gl, 280, 15, l_gl, c_gl)
    vp8l_build_huff(f_r, 256, 15, l_r, c_r)
    vp8l_build_huff(f_b, 256, 15, l_b, c_b)
    vp8l_build_huff(f_a, 256, 15, l_a, c_a)
    vp8l_build_huff(f_d, 40, 15, l_d, c_d)

    vp8l_put(bw, 0, 1) // color cache = 0
    if has_meta == 1:
        vp8l_put(bw, 0, 1) // meta prefix = 0
    vp8l_write_tree(bw, l_gl, 280)
    vp8l_write_tree(bw, l_r, 256)
    vp8l_write_tree(bw, l_b, 256)
    vp8l_write_tree(bw, l_a, 256)
    vp8l_write_tree(bw, l_d, 40)

    ti := 0
    while ti < ntok:
        if ptr_read(ptr_add(tok_op, ti * 8)) == 1:
            mlen := ptr_read(ptr_add(tok_a, ti * 8))
            mdist := ptr_read(ptr_add(tok_b, ti * 8))
            lsym := 0
            leb := 0
            lev := 0
            vp8l_prefix_code(mlen, lsym, leb, lev)
            gl_sym := 256 + lsym
            vp8l_put(bw, ptr_read(ptr_add(c_gl, gl_sym * 8)), ptr_read(ptr_add(l_gl, gl_sym * 8)))
            if leb > 0:
                vp8l_put(bw, lev, leb)
            dsym := 0
            deb := 0
            dev := 0
            vp8l_dist_code(mdist, dsym, deb, dev)
            vp8l_put(bw, ptr_read(ptr_add(c_d, dsym * 8)), ptr_read(ptr_add(l_d, dsym * 8)))
            if deb > 0:
                vp8l_put(bw, dev, deb)
        else:
            pix_i := ptr_read(ptr_add(tok_a, ti * 8))
            o := pix_i * 4
            r := ptr_read_u8(ptr_add(px, o))
            g := ptr_read_u8(ptr_add(px, o + 1))
            b := ptr_read_u8(ptr_add(px, o + 2))
            a := ptr_read_u8(ptr_add(px, o + 3))
            vp8l_put(bw, ptr_read(ptr_add(c_gl, g * 8)), ptr_read(ptr_add(l_gl, g * 8)))
            vp8l_put(bw, ptr_read(ptr_add(c_r, r * 8)), ptr_read(ptr_add(l_r, r * 8)))
            vp8l_put(bw, ptr_read(ptr_add(c_b, b * 8)), ptr_read(ptr_add(l_b, b * 8)))
            vp8l_put(bw, ptr_read(ptr_add(c_a, a * 8)), ptr_read(ptr_add(l_a, a * 8)))
        ti = ti + 1

    mem_free(l_gl)
    mem_free(c_gl)
    mem_free(l_r)
    mem_free(c_r)
    mem_free(l_b)
    mem_free(c_b)
    mem_free(l_a)
    mem_free(c_a)
    mem_free(l_d)
    mem_free(c_d)
    mem_free(f_gl)
    mem_free(f_r)
    mem_free(f_b)
    mem_free(f_a)
    mem_free(f_d)
    mem_free(head)
    mem_free(tok_op)
    mem_free(tok_a)
    mem_free(tok_b)

fn vp8l_pred_chan(mode: int, l: int, t: int, tl: int) -> int:
    if mode == 1:
        return l
    if mode == 2:
        return t
    if mode == 7:
        return (l + t) >> 1
    // mode 11: Select (Paeth)
    pa := t - tl
    if pa < 0: pa = -pa
    pb := l - tl
    if pb < 0: pb = -pb
    if pa <= pb:
        return l
    return t

fn enc_vp8l_buf(img: RawImage, method: int) -> ByteBuf:
    w := img.width
    h := img.height
    npix := w * h
    // Check if image fits in <= 256-color Palette (Color Indexing transform)
    pal := mem_alloc(256 * 8)
    ncolors := 0
    too_many := 0
    i := 0
    while i < npix:
        c := ptr_read_i32(ptr_add(img.rgba, i * 4))
        found := 0
        pi := 0
        while pi < ncolors:
            if ptr_read(ptr_add(pal, pi * 8)) == c:
                found = 1
                break
            pi = pi + 1
        if found == 0:
            if ncolors >= 256:
                too_many = 1
                break
            ptr_write(ptr_add(pal, ncolors * 8), c)
            ncolors = ncolors + 1
        i = i + 1

    if too_many == 0 and ncolors >= 1 and ncolors <= 256:
        // Encode using Color Indexing (type=3) + pixel packing
        xbits := 0
        if ncolors <= 2: xbits = 3
        elif ncolors <= 4: xbits = 2
        elif ncolors <= 16: xbits = 1
        ppb := 1 << xbits
        pw := (w + ppb - 1) / ppb
        p_npix := pw * h
        p_px := mem_alloc(p_npix * 4)
        y := 0
        while y < h:
            bx := 0
            while bx < pw:
                packed_g := 0
                si := 0
                while si < ppb:
                    sx := bx * ppb + si
                    if sx < w:
                        c := ptr_read_i32(ptr_add(img.rgba, (y * w + sx) * 4))
                        cidx := 0
                        pi := 0
                        while pi < ncolors:
                            if ptr_read(ptr_add(pal, pi * 8)) == c:
                                cidx = pi
                                break
                            pi = pi + 1
                        packed_g = packed_g | (cidx << (si * (8 >> xbits)))
                    si = si + 1
                po := (y * pw + bx) * 4
                ptr_write_u8(ptr_add(p_px, po), 0)
                ptr_write_u8(ptr_add(p_px, po + 1), packed_g)
                ptr_write_u8(ptr_add(p_px, po + 2), 0)
                ptr_write_u8(ptr_add(p_px, po + 3), 255)
                bx = bx + 1
            y = y + 1

        // Delta-encode palette entries (first entry raw, rest delta from prev)
        pal_px := mem_alloc(ncolors * 4)
        pi := 0
        pr := 0
        pg := 0
        pb := 0
        pa := 0
        while pi < ncolors:
            c := ptr_read(ptr_add(pal, pi * 8))
            r := c & 255
            g := (c >> 8) & 255
            b := (c >> 16) & 255
            a := (c >> 24) & 255
            dr := (r - pr) & 255
            dg := (g - pg) & 255
            db := (b - pb) & 255
            da := (a - pa) & 255
            po := pi * 4
            ptr_write_u8(ptr_add(pal_px, po), dr)
            ptr_write_u8(ptr_add(pal_px, po + 1), dg)
            ptr_write_u8(ptr_add(pal_px, po + 2), db)
            ptr_write_u8(ptr_add(pal_px, po + 3), da)
            pr = r
            pg = g
            pb = b
            pa = a
            pi = pi + 1

        bw := vp8l_bw_new(p_npix * 2 + 2048)
        vp8l_put(bw, 47, 8)
        vp8l_put(bw, w - 1, 14)
        vp8l_put(bw, h - 1, 14)
        vp8l_put(bw, img.has_alpha, 1)
        vp8l_put(bw, 0, 3)
        // Transform: Color Indexing (present=1, type=3, color_table_size-1 in 8 bits, palette sub-image, next=0)
        vp8l_put(bw, 1, 1)
        vp8l_put(bw, 3, 2)
        vp8l_put(bw, ncolors - 1, 8)
        vp8l_encode_image_data(bw, pal_px, ncolors, method, 0, 0)
        vp8l_put(bw, 0, 1) // no more transforms
        vp8l_encode_image_data(bw, p_px, p_npix, method, 1, 1)
        vp8l_flush(bw)
        mem_free(pal_px)
        mem_free(p_px)
        mem_free(pal)
        return bw.buf
    mem_free(pal)

    // For >256 colors: Predictor Transform (32x32 blocks, best of modes 1,2,7,11) + SubtractGreen
    tbits := 5 // 32x32 tiles
    tsize := 32
    tw := (w + tsize - 1) >> tbits
    th := (h + tsize - 1) >> tbits
    t_px := mem_alloc(tw * th * 4)
    px := mem_alloc(npix * 4)
    modes := [1, 2, 7]
    ty := 0
    while ty < th:
        tx := 0
        while tx < tw:
            y0 := ty * tsize
            x0 := tx * tsize
            y1 := y0 + tsize
            if y1 > h: y1 = h
            x1 := x0 + tsize
            if x1 > w: x1 = w
            best_m := 7
            best_sad := 2147483647
            mi := 0
            while mi < 3:
                md := modes[(mi)]
                sad := 0
                y := y0
                while y < y1:
                    x := x0
                    while x < x1:
                        o := (y * w + x) * 4
                        r := ptr_read_u8(ptr_add(img.rgba, o))
                        g := ptr_read_u8(ptr_add(img.rgba, o + 1))
                        b := ptr_read_u8(ptr_add(img.rgba, o + 2))
                        pr := 0
                        pg := 0
                        pb := 0
                        if x > 0 and y > 0:
                            ol := o - 4
                            ot := o - w * 4
                            otl := ot - 4
                            pr = vp8l_pred_chan(md, ptr_read_u8(ptr_add(img.rgba, ol)), ptr_read_u8(ptr_add(img.rgba, ot)), ptr_read_u8(ptr_add(img.rgba, otl)))
                            pg = vp8l_pred_chan(md, ptr_read_u8(ptr_add(img.rgba, ol + 1)), ptr_read_u8(ptr_add(img.rgba, ot + 1)), ptr_read_u8(ptr_add(img.rgba, otl + 1)))
                            pb = vp8l_pred_chan(md, ptr_read_u8(ptr_add(img.rgba, ol + 2)), ptr_read_u8(ptr_add(img.rgba, ot + 2)), ptr_read_u8(ptr_add(img.rgba, otl + 2)))
                        elif y > 0:
                            ot := o - w * 4
                            pr = ptr_read_u8(ptr_add(img.rgba, ot))
                            pg = ptr_read_u8(ptr_add(img.rgba, ot + 1))
                            pb = ptr_read_u8(ptr_add(img.rgba, ot + 2))
                        elif x > 0:
                            ol := o - 4
                            pr = ptr_read_u8(ptr_add(img.rgba, ol))
                            pg = ptr_read_u8(ptr_add(img.rgba, ol + 1))
                            pb = ptr_read_u8(ptr_add(img.rgba, ol + 2))
                        dr := (r - pr) & 255
                        if dr > 128: dr = 256 - dr
                        dg := (g - pg) & 255
                        if dg > 128: dg = 256 - dg
                        db := (b - pb) & 255
                        if db > 128: db = 256 - db
                        sad = sad + dr + dg + db
                        x = x + 1
                    y = y + 1
                if sad < best_sad:
                    best_sad = sad
                    best_m = md
                mi = mi + 1
            to := (ty * tw + tx) * 4
            ptr_write_u8(ptr_add(t_px, to), 0)
            ptr_write_u8(ptr_add(t_px, to + 1), best_m)
            ptr_write_u8(ptr_add(t_px, to + 2), 0)
            ptr_write_u8(ptr_add(t_px, to + 3), 255)
            // Apply Predictor + SubtractGreen to tile
            y := y0
            while y < y1:
                x := x0
                while x < x1:
                    o := (y * w + x) * 4
                    r := ptr_read_u8(ptr_add(img.rgba, o))
                    g := ptr_read_u8(ptr_add(img.rgba, o + 1))
                    b := ptr_read_u8(ptr_add(img.rgba, o + 2))
                    a := ptr_read_u8(ptr_add(img.rgba, o + 3))
                    pr := 0
                    pg := 0
                    pb := 0
                    pa := 255
                    if x > 0 and y > 0:
                        ol := o - 4
                        ot := o - w * 4
                        otl := ot - 4
                        pr = vp8l_pred_chan(best_m, ptr_read_u8(ptr_add(img.rgba, ol)), ptr_read_u8(ptr_add(img.rgba, ot)), ptr_read_u8(ptr_add(img.rgba, otl)))
                        pg = vp8l_pred_chan(best_m, ptr_read_u8(ptr_add(img.rgba, ol + 1)), ptr_read_u8(ptr_add(img.rgba, ot + 1)), ptr_read_u8(ptr_add(img.rgba, otl + 1)))
                        pb = vp8l_pred_chan(best_m, ptr_read_u8(ptr_add(img.rgba, ol + 2)), ptr_read_u8(ptr_add(img.rgba, ot + 2)), ptr_read_u8(ptr_add(img.rgba, otl + 2)))
                        pa = vp8l_pred_chan(best_m, ptr_read_u8(ptr_add(img.rgba, ol + 3)), ptr_read_u8(ptr_add(img.rgba, ot + 3)), ptr_read_u8(ptr_add(img.rgba, otl + 3)))
                    elif y > 0:
                        ot := o - w * 4
                        pr = ptr_read_u8(ptr_add(img.rgba, ot))
                        pg = ptr_read_u8(ptr_add(img.rgba, ot + 1))
                        pb = ptr_read_u8(ptr_add(img.rgba, ot + 2))
                        pa = ptr_read_u8(ptr_add(img.rgba, ot + 3))
                    elif x > 0:
                        ol := o - 4
                        pr = ptr_read_u8(ptr_add(img.rgba, ol))
                        pg = ptr_read_u8(ptr_add(img.rgba, ol + 1))
                        pb = ptr_read_u8(ptr_add(img.rgba, ol + 2))
                        pa = ptr_read_u8(ptr_add(img.rgba, ol + 3))
                    rr := (r - pr) & 255
                    gg := (g - pg) & 255
                    bb := (b - pb) & 255
                    aa := (a - pa) & 255
                    rr2 := (rr - gg) & 255
                    bb2 := (bb - gg) & 255
                    ptr_write_u8(ptr_add(px, o), rr2)
                    ptr_write_u8(ptr_add(px, o + 1), gg)
                    ptr_write_u8(ptr_add(px, o + 2), bb2)
                    ptr_write_u8(ptr_add(px, o + 3), aa)
                    x = x + 1
                y = y + 1
            tx = tx + 1
        ty = ty + 1

    bw := vp8l_bw_new(npix * 2 + 2048)
    vp8l_put(bw, 47, 8)
    vp8l_put(bw, w - 1, 14)
    vp8l_put(bw, h - 1, 14)
    vp8l_put(bw, img.has_alpha, 1)
    vp8l_put(bw, 0, 3)
    // Transform 1: Predictor (present=1, type=0, size_bits-2=3, mode sub-image)
    vp8l_put(bw, 1, 1)
    vp8l_put(bw, 0, 2)
    vp8l_put(bw, tbits - 2, 3)
    vp8l_encode_image_data(bw, t_px, tw * th, method, 0, 0)
    // Transform 2: SubtractGreen (present=1, type=2, next=0)
    vp8l_put(bw, 1, 1)
    vp8l_put(bw, 2, 2)
    vp8l_put(bw, 0, 1)
    vp8l_encode_image_data(bw, px, npix, method, 1, 1)
    vp8l_flush(bw)
    mem_free(t_px)
    mem_free(px)
    return bw.buf

fn enc_write_webp_vp8l(img: RawImage, out_path: string, method: int) -> int:
    payload := enc_vp8l_buf(img, method)
    rc := vp8_write_webp_container(out_path, 1, payload.data, payload.len, img)
    bb_free(payload)
    return rc

fn enc_quant_chan(v: int, step: int) -> int:
    if step <= 1:
        return v
    q := ((v + step / 2) / step) * step
    if q > 255:
        q = 255
    return q

fn enc_write_webp(img: RawImage, out_path: string, quality: int, method: int, lossless: int) -> int:
    if img.ok == 0 or img.width <= 0 or img.height <= 0 or img.rgba == null:
        return 1
    if lossless == 1 or quality >= 100:
        return enc_write_webp_vp8l(img, out_path, method)
    if img.has_alpha == 0:
        return enc_write_webp_vp8(img, out_path, quality, method)
    // Lossy quality step: q=92 -> step=4, q=78 -> step=12, q=50 -> step=28, q=30 -> step=44
    step := 1
    if quality < 100:
        step = (100 - quality) * 55 / 100 + 2
        if quality >= 90:
            step = (100 - quality) / 2 + 1
    if step <= 1:
        return enc_write_webp_vp8l(img, out_path, method)
    npix := img.width * img.height
    qbuf := mem_alloc(npix * 4)
    snap := step / 2
    pr := -1
    pg := -1
    pb := -1
    i := 0
    while i < npix:
        o := i * 4
        r := enc_quant_chan(ptr_read_u8(ptr_add(img.rgba, o)), step)
        g := enc_quant_chan(ptr_read_u8(ptr_add(img.rgba, o + 1)), step)
        b := enc_quant_chan(ptr_read_u8(ptr_add(img.rgba, o + 2)), step)
        a := ptr_read_u8(ptr_add(img.rgba, o + 3))
        if (i % img.width) != 0 and pr >= 0:
            dr := r - pr
            if dr < 0: dr = -dr
            dg := g - pg
            if dg < 0: dg = -dg
            db := b - pb
            if db < 0: db = -db
            if dr <= snap and dg <= snap and db <= snap:
                r = pr
                g = pg
                b = pb
        pr = r
        pg = g
        pb = b
        if img.has_alpha == 1 and step > 4:
            a = enc_quant_chan(a, step / 2)
        img_px(qbuf, i, r, g, b, a)
        i = i + 1
    qimg := RawImage()
    qimg.ok = 1
    qimg.width = img.width
    qimg.height = img.height
    qimg.has_alpha = img.has_alpha
    qimg.rgba = qbuf
    qimg.exif_bytes = img.exif_bytes
    qimg.iccp_bytes = img.iccp_bytes
    qimg.xmp_bytes = img.xmp_bytes
    rc := enc_write_webp_vp8l(qimg, out_path, method)
    mem_free(qbuf)
    return rc
