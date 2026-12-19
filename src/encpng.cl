// Pure-Cluster 24-bit RGB / 32-bit RGBA PNG Encoder (Sub filter + Fixed-Huffman DEFLATE + CRC32 + Adler32).

import src.binbuf
import src.image

fn crc32_bytes(data: ptr, start: int, length: int) -> int:
    mut crc := 4294967295
    mut i := 0
    while i < length:
        b := ptr_read_u8(ptr_add(data, start + i)) & 255
        crc = crc ^ b
        mut k := 0
        while k < 8:
            if (crc & 1) != 0:
                crc = (crc >> 1) ^ 3988292384
            else:
                crc = crc >> 1
            k += 1
        i += 1
    return crc ^ 4294967295

fn adler32_bytes(data: ptr, length: int) -> int:
    mut s1 := 1
    mut s2 := 0
    mut i := 0
    while i < length:
        s1 = (s1 + (ptr_read_u8(ptr_add(data, i)) & 255)) % 65521
        s2 = (s2 + s1) % 65521
        i += 1
    return ((s2 & 65535) << 16) | (s1 & 65535)

fn png_push_chunk(&out: BinBuf, tag: string, payload: BinBuf):
    bin_push_u32be(&out, payload.len)
    tag_start := out.len
    bin_push_str(&out, tag)
    if payload.len > 0:
        bin_ensure(&out, payload.len)
        memcpy(ptr_add(out.data, out.len), payload.data, payload.len)
        out.len += payload.len
    crc := crc32_bytes(out.data, tag_start, 4 + payload.len)
    bin_push_u32be(&out, crc)

model DeflateBw:
    buf: BinBuf
    bitbuf: int
    bitcnt: int

fn df_put_lsb(&w: DeflateBw, val: int, nbits: int):
    if nbits <= 0:
        return
    w.bitbuf = w.bitbuf | ((val & ((1 << nbits) - 1)) << w.bitcnt)
    w.bitcnt += nbits
    while w.bitcnt >= 8:
        bin_push(&w.buf, w.bitbuf & 255)
        w.bitbuf = w.bitbuf >> 8
        w.bitcnt -= 8

fn df_put_msb(&w: DeflateBw, code: int, nbits: int):
    mut i := nbits - 1
    while i >= 0:
        df_put_lsb(&w, (code >> i) & 1, 1)
        i -= 1

fn df_emit_lit(&w: DeflateBw, sym: int):
    if sym <= 143:
        df_put_msb(&w, 48 + sym, 8)
    elif sym <= 255:
        df_put_msb(&w, 400 + (sym - 144), 9)
    elif sym == 256:
        df_put_msb(&w, 0, 7)

fn df_emit_len(&w: DeflateBw, length: int):
    if length == 258:
        df_put_msb(&w, 197, 8)
        return
    base_lens := [
        3, 4, 5, 6, 7, 8, 9, 10,
        11, 13, 15, 17, 19, 23, 27, 31,
        35, 43, 51, 59, 67, 83, 99, 115,
        131, 163, 195, 227
    ]
    ebits := [
        0, 0, 0, 0, 0, 0, 0, 0,
        1, 1, 1, 1, 2, 2, 2, 2,
        3, 3, 3, 3, 4, 4, 4, 4,
        5, 5, 5, 5
    ]
    mut idx := 27
    while idx > 0 and base_lens[idx] > length:
        idx -= 1
    sym := 257 + idx
    if sym <= 279:
        df_put_msb(&w, sym - 256, 7)
    else:
        df_put_msb(&w, 192 + (sym - 280), 8)
    eb := ebits[idx]
    if eb > 0:
        df_put_lsb(&w, length - base_lens[idx], eb)

fn df_emit_dist(&w: DeflateBw, dist: int):
    base_dists := [
        1, 2, 3, 4, 5, 7, 9, 13, 17, 25,
        33, 49, 65, 97, 129, 193, 257, 385, 513, 769,
        1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577
    ]
    ebits := [
        0, 0, 0, 0, 1, 1, 2, 2, 3, 3,
        4, 4, 5, 5, 6, 6, 7, 7, 8, 8,
        9, 9, 10, 10, 11, 11, 12, 12, 13, 13
    ]
    mut idx := 29
    while idx > 0 and base_dists[idx] > dist:
        idx -= 1
    df_put_msb(&w, idx, 5)
    eb := ebits[idx]
    if eb > 0:
        df_put_lsb(&w, dist - base_dists[idx], eb)

fn df_rev_bits(code: int, nbits: int) -> int:
    mut res := 0
    mut c := code
    mut i := 0
    while i < nbits:
        res = (res << 1) | (c & 1)
        c = c >> 1
        i += 1
    return res

// Build length-limited canonical DEFLATE Huffman table (pre-reversed codes for O(1) LSB emit)
fn df_build_huff(freq_in: ptr, n_syms: int, max_bits: int, lens_out: ptr, rcodes_out: ptr):
    mut active := 0
    mut single_sym := 0
    mut i := 0
    while i < n_syms:
        ptr_write_i32(ptr_add(lens_out, i * 4), 0)
        ptr_write_i32(ptr_add(rcodes_out, i * 4), 0)
        if ptr_read_i32(ptr_add(freq_in, i * 4)) > 0:
            active += 1
            single_sym = i
        i += 1

    if active == 0:
        ptr_write_i32(lens_out, 1)
        return
    if active == 1:
        ptr_write_i32(ptr_add(lens_out, single_sym * 4), 1)
        return

    freq := mem_alloc(n_syms * 4)
    cs := mem_alloc(n_syms * 4)
    others := mem_alloc(n_syms * 4)
    i = 0
    while i < n_syms:
        ptr_write_i32(ptr_add(freq, i * 4), ptr_read_i32(ptr_add(freq_in, i * 4)))
        ptr_write_i32(ptr_add(cs, i * 4), 0)
        ptr_write_i32(ptr_add(others, i * 4), -1)
        i += 1

    while true:
        mut c1 := -1
        mut v1 := 2147483647
        i = 0
        while i < n_syms:
            f := ptr_read_i32(ptr_add(freq, i * 4))
            if f > 0 and f <= v1:
                v1 = f
                c1 = i
            i += 1
        mut c2 := -1
        mut v2 := 2147483647
        i = 0
        while i < n_syms:
            if i != c1:
                f := ptr_read_i32(ptr_add(freq, i * 4))
                if f > 0 and f <= v2:
                    v2 = f
                    c2 = i
            i += 1
        if c2 < 0:
            break
        ptr_write_i32(ptr_add(freq, c1 * 4), v1 + v2)
        ptr_write_i32(ptr_add(freq, c2 * 4), 0)
        ptr_write_i32(ptr_add(cs, c1 * 4), ptr_read_i32(ptr_add(cs, c1 * 4)) + 1)
        while ptr_read_i32(ptr_add(others, c1 * 4)) >= 0:
            c1 = ptr_read_i32(ptr_add(others, c1 * 4))
            ptr_write_i32(ptr_add(cs, c1 * 4), ptr_read_i32(ptr_add(cs, c1 * 4)) + 1)
        ptr_write_i32(ptr_add(others, c1 * 4), c2)
        ptr_write_i32(ptr_add(cs, c2 * 4), ptr_read_i32(ptr_add(cs, c2 * 4)) + 1)
        while ptr_read_i32(ptr_add(others, c2 * 4)) >= 0:
            c2 = ptr_read_i32(ptr_add(others, c2 * 4))
            ptr_write_i32(ptr_add(cs, c2 * 4), ptr_read_i32(ptr_add(cs, c2 * 4)) + 1)

    // Count bit lengths up to 32, then length-limit to max_bits (Kraft invariant)
    bl_count := mem_alloc(33 * 4)
    i = 0
    while i < 33:
        ptr_write_i32(ptr_add(bl_count, i * 4), 0)
        i += 1
    i = 0
    while i < n_syms:
        if ptr_read_i32(ptr_add(freq_in, i * 4)) > 0:
            l := ptr_read_i32(ptr_add(cs, i * 4))
            cl := if l > 32: 32 else: l
            ptr_write_i32(ptr_add(bl_count, cl * 4), ptr_read_i32(ptr_add(bl_count, cl * 4)) + 1)
        i += 1

    mut bl := 32
    while bl > max_bits:
        while ptr_read_i32(ptr_add(bl_count, bl * 4)) > 0:
            mut j := bl - 2
            while ptr_read_i32(ptr_add(bl_count, j * 4)) == 0:
                j -= 1
            ptr_write_i32(ptr_add(bl_count, bl * 4), ptr_read_i32(ptr_add(bl_count, bl * 4)) - 2)
            ptr_write_i32(ptr_add(bl_count, (bl - 1) * 4), ptr_read_i32(ptr_add(bl_count, (bl - 1) * 4)) + 1)
            ptr_write_i32(ptr_add(bl_count, (j + 1) * 4), ptr_read_i32(ptr_add(bl_count, (j + 1) * 4)) + 2)
            ptr_write_i32(ptr_add(bl_count, j * 4), ptr_read_i32(ptr_add(bl_count, j * 4)) - 1)
        bl -= 1

    // Assign canonical lengths (shortest lengths to highest-frequency symbols)
    // Sort active symbols by (orig_codesize asc, sym asc)
    syms := mem_alloc(n_syms * 4)
    mut n_act := 0
    i = 0
    while i < n_syms:
        if ptr_read_i32(ptr_add(freq_in, i * 4)) > 0:
            ptr_write_i32(ptr_add(syms, n_act * 4), i)
            n_act += 1
        i += 1

    // Insertion sort active symbols by codesize ascending
    mut a := 1
    while a < n_act:
        key_s := ptr_read_i32(ptr_add(syms, a * 4))
        key_c := ptr_read_i32(ptr_add(cs, key_s * 4))
        mut b := a - 1
        while b >= 0:
            bs := ptr_read_i32(ptr_add(syms, b * 4))
            bc := ptr_read_i32(ptr_add(cs, bs * 4))
            if bc > key_c:
                ptr_write_i32(ptr_add(syms, (b + 1) * 4), bs)
                b -= 1
            else:
                break
        ptr_write_i32(ptr_add(syms, (b + 1) * 4), key_s)
        a += 1

    mut si := 0
    mut l := 1
    while l <= max_bits:
        mut cnt := ptr_read_i32(ptr_add(bl_count, l * 4))
        while cnt > 0 and si < n_act:
            s := ptr_read_i32(ptr_add(syms, si * 4))
            ptr_write_i32(ptr_add(lens_out, s * 4), l)
            si += 1
            cnt -= 1
        l += 1

    // Compute canonical codes & bit-reverse them
    next_code := mem_alloc(33 * 4)
    mut code := 0
    ptr_write_i32(next_code, 0)
    mut bits := 1
    while bits <= max_bits:
        code = (code + ptr_read_i32(ptr_add(bl_count, (bits - 1) * 4))) << 1
        ptr_write_i32(ptr_add(next_code, bits * 4), code)
        bits += 1

    i = 0
    while i < n_syms:
        len_i := ptr_read_i32(ptr_add(lens_out, i * 4))
        if len_i > 0:
            nc := ptr_read_i32(ptr_add(next_code, len_i * 4))
            ptr_write_i32(ptr_add(next_code, len_i * 4), nc + 1)
            ptr_write_i32(ptr_add(rcodes_out, i * 4), df_rev_bits(nc, len_i))
        i += 1

    mem_free(freq)
    mem_free(cs)
    mem_free(others)
    mem_free(bl_count)
    mem_free(syms)
    mem_free(next_code)

fn zlib_compress_dynamic(raw: BinBuf) -> BinBuf:
    base_lens := [3,4,5,6,7,8,9,10,11,13,15,17,19,23,27,31,35,43,51,59,67,83,99,115,131,163,195,227,258]
    l_ebits   := [0,0,0,0,0,0,0,0,1,1,1,1,2,2,2,2,3,3,3,3,4,4,4,4,5,5,5,5,0]
    base_dists := [1,2,3,4,5,7,9,13,17,25,33,49,65,97,129,193,257,385,513,769,1025,1537,2049,3073,4097,6145,8193,12289,16385,24577]
    d_ebits    := [0,0,0,0,1,1,2,2,3,3,4,4,5,5,6,6,7,7,8,8,9,9,10,10,11,11,12,12,13,13]
    cl_order   := [16,17,18,0,8,7,9,6,10,5,11,4,12,3,13,2,14,1,15]

    mut w := DeflateBw(buf: bin_new((raw.len / 2) + 256), bitbuf: 0, bitcnt: 0)
    bin_push(&w.buf, 120) // CMF
    bin_push(&w.buf, 156) // FLG

    n := raw.len
    // 32KB hash-chain LZ77
    head := mem_alloc(32768 * 4)
    prev := mem_alloc(32768 * 4)
    mut hi := 0
    while hi < 32768:
        ptr_write_i32(ptr_add(head, hi * 4), -1)
        ptr_write_i32(ptr_add(prev, hi * 4), -1)
        hi += 1

    max_toks := 32768
    tok_lit  := mem_alloc(max_toks * 4) // 0..255 literal, or 257..285 len code
    tok_lex  := mem_alloc(max_toks * 4) // len extra val
    tok_dsym := mem_alloc(max_toks * 4) // dist code 0..29
    tok_dex  := mem_alloc(max_toks * 4) // dist extra val

    lit_freq  := mem_alloc(286 * 4)
    dist_freq := mem_alloc(30 * 4)
    lit_lens  := mem_alloc(286 * 4)
    lit_rcod  := mem_alloc(286 * 4)
    dist_lens := mem_alloc(30 * 4)
    dist_rcod := mem_alloc(30 * 4)
    cl_freq   := mem_alloc(19 * 4)
    cl_lens   := mem_alloc(19 * 4)
    cl_rcod   := mem_alloc(19 * 4)
    rle_sym   := mem_alloc(320 * 4)
    rle_ex    := mem_alloc(320 * 4)

    mut pos := 0
    while pos < n or pos == 0:
        mut k := 0
        while k < 286:
            ptr_write_i32(ptr_add(lit_freq, k * 4), 0)
            k += 1
        k = 0
        while k < 30:
            ptr_write_i32(ptr_add(dist_freq, k * 4), 0)
            k += 1

        mut n_toks := 0
        while pos < n and n_toks < max_toks:
            mut best_len := 0
            mut best_dist := 0
            if pos + 2 < n:
                b0 := ptr_read_u8(ptr_add(raw.data, pos)) & 255
                b1 := ptr_read_u8(ptr_add(raw.data, pos + 1)) & 255
                b2 := ptr_read_u8(ptr_add(raw.data, pos + 2)) & 255
                h := ((b0 << 10) ^ (b1 << 5) ^ b2) & 32767
                mut cur := ptr_read_i32(ptr_add(head, h * 4))
                ptr_write_i32(ptr_add(prev, (pos & 32767) * 4), cur)
                ptr_write_i32(ptr_add(head, h * 4), pos)

                max_l := if (n - pos) < 258: (n - pos) else: 258
                mut steps := 0
                while cur >= 0 and (pos - cur) <= 32768 and steps < 16:
                    if ptr_read_u8(ptr_add(raw.data, cur + best_len)) == ptr_read_u8(ptr_add(raw.data, pos + best_len)):
                        mut ml := 0
                        while ml < max_l and ptr_read_u8(ptr_add(raw.data, cur + ml)) == ptr_read_u8(ptr_add(raw.data, pos + ml)):
                            ml += 1
                        if ml >= 3 and ml > best_len:
                            best_len = ml
                            best_dist = pos - cur
                            if best_len >= 128:
                                break
                    cur = ptr_read_i32(ptr_add(prev, (cur & 32767) * 4))
                    steps += 1

            if best_len >= 3:
                // Insert skipped positions into hash chain (up to 3 for speed)
                mut skip := 1
                limit_skip := if best_len < 4: best_len else: 4
                while skip < limit_skip and (pos + skip + 2) < n:
                    sp := pos + skip
                    sb0 := ptr_read_u8(ptr_add(raw.data, sp)) & 255
                    sb1 := ptr_read_u8(ptr_add(raw.data, sp + 1)) & 255
                    sb2 := ptr_read_u8(ptr_add(raw.data, sp + 2)) & 255
                    sh := ((sb0 << 10) ^ (sb1 << 5) ^ sb2) & 32767
                    scur := ptr_read_i32(ptr_add(head, sh * 4))
                    ptr_write_i32(ptr_add(prev, (sp & 32767) * 4), scur)
                    ptr_write_i32(ptr_add(head, sh * 4), sp)
                    skip += 1

                // Find length symbol
                mut li := 0
                while li < 28 and best_len >= base_lens[li + 1]:
                    li += 1
                lsym := 257 + li
                lex := best_len - base_lens[li]

                // Find dist symbol
                mut di := 0
                while di < 29 and best_dist >= base_dists[di + 1]:
                    di += 1
                dex := best_dist - base_dists[di]

                ptr_write_i32(ptr_add(tok_lit, n_toks * 4), lsym)
                ptr_write_i32(ptr_add(tok_lex, n_toks * 4), lex)
                ptr_write_i32(ptr_add(tok_dsym, n_toks * 4), di)
                ptr_write_i32(ptr_add(tok_dex, n_toks * 4), dex)
                ptr_write_i32(ptr_add(lit_freq, lsym * 4), ptr_read_i32(ptr_add(lit_freq, lsym * 4)) + 1)
                ptr_write_i32(ptr_add(dist_freq, di * 4), ptr_read_i32(ptr_add(dist_freq, di * 4)) + 1)
                n_toks += 1
                pos += best_len
            else:
                lit := ptr_read_u8(ptr_add(raw.data, pos)) & 255
                ptr_write_i32(ptr_add(tok_lit, n_toks * 4), lit)
                ptr_write_i32(ptr_add(lit_freq, lit * 4), ptr_read_i32(ptr_add(lit_freq, lit * 4)) + 1)
                n_toks += 1
                pos += 1

        // EOB
        ptr_write_i32(ptr_add(lit_freq, 256 * 4), 1)
        is_final := if pos >= n: 1 else: 0

        df_build_huff(lit_freq, 286, 15, lit_lens, lit_rcod)
        df_build_huff(dist_freq, 30, 15, dist_lens, dist_rcod)

        mut hlit := 286
        while hlit > 257 and ptr_read_i32(ptr_add(lit_lens, (hlit - 1) * 4)) == 0:
            hlit -= 1
        mut hdist := 30
        while hdist > 1 and ptr_read_i32(ptr_add(dist_lens, (hdist - 1) * 4)) == 0:
            hdist -= 1

        // RLE-encode lit_lens[0..hlit-1] + dist_lens[0..hdist-1]
        k = 0
        while k < 19:
            ptr_write_i32(ptr_add(cl_freq, k * 4), 0)
            k += 1
        mut n_rle := 0
        tot_cl := hlit + hdist
        mut ci := 0
        while ci < tot_cl:
            cur_l := if ci < hlit: ptr_read_i32(ptr_add(lit_lens, ci * 4)) else: ptr_read_i32(ptr_add(dist_lens, (ci - hlit) * 4))
            mut rep := 1
            while (ci + rep) < tot_cl:
                nxt_l := if (ci + rep) < hlit: ptr_read_i32(ptr_add(lit_lens, (ci + rep) * 4)) else: ptr_read_i32(ptr_add(dist_lens, (ci + rep - hlit) * 4))
                if nxt_l != cur_l:
                    break
                rep += 1
            if cur_l == 0:
                if rep >= 11:
                    use_r := if rep > 138: 138 else: rep
                    ptr_write_i32(ptr_add(rle_sym, n_rle * 4), 18)
                    ptr_write_i32(ptr_add(rle_ex, n_rle * 4), use_r - 11)
                    ptr_write_i32(ptr_add(cl_freq, 18 * 4), ptr_read_i32(ptr_add(cl_freq, 18 * 4)) + 1)
                    n_rle += 1
                    ci += use_r
                elif rep >= 3:
                    ptr_write_i32(ptr_add(rle_sym, n_rle * 4), 17)
                    ptr_write_i32(ptr_add(rle_ex, n_rle * 4), rep - 3)
                    ptr_write_i32(ptr_add(cl_freq, 17 * 4), ptr_read_i32(ptr_add(cl_freq, 17 * 4)) + 1)
                    n_rle += 1
                    ci += rep
                else:
                    ptr_write_i32(ptr_add(rle_sym, n_rle * 4), 0)
                    ptr_write_i32(ptr_add(rle_ex, n_rle * 4), 0)
                    ptr_write_i32(ptr_add(cl_freq, 0), ptr_read_i32(ptr_add(cl_freq, 0)) + 1)
                    n_rle += 1
                    ci += 1
            else:
                ptr_write_i32(ptr_add(rle_sym, n_rle * 4), cur_l)
                ptr_write_i32(ptr_add(rle_ex, n_rle * 4), 0)
                ptr_write_i32(ptr_add(cl_freq, cur_l * 4), ptr_read_i32(ptr_add(cl_freq, cur_l * 4)) + 1)
                n_rle += 1
                ci += 1
                // Repeat previous non-zero length with code 16 (3..6)
                mut rem := rep - 1
                while rem >= 3:
                    use_r := if rem > 6: 6 else: rem
                    ptr_write_i32(ptr_add(rle_sym, n_rle * 4), 16)
                    ptr_write_i32(ptr_add(rle_ex, n_rle * 4), use_r - 3)
                    ptr_write_i32(ptr_add(cl_freq, 16 * 4), ptr_read_i32(ptr_add(cl_freq, 16 * 4)) + 1)
                    n_rle += 1
                    ci += use_r
                    rem -= use_r

        df_build_huff(cl_freq, 19, 7, cl_lens, cl_rcod)
        mut hclen := 19
        while hclen > 4 and ptr_read_i32(ptr_add(cl_lens, cl_order[hclen - 1] * 4)) == 0:
            hclen -= 1

        // Emit dynamic block header
        df_put_lsb(&w, is_final, 1)
        df_put_lsb(&w, 2, 2) // BTYPE = 2 (dynamic Huffman)
        df_put_lsb(&w, hlit - 257, 5)
        df_put_lsb(&w, hdist - 1, 5)
        df_put_lsb(&w, hclen - 4, 4)

        k = 0
        while k < hclen:
            df_put_lsb(&w, ptr_read_i32(ptr_add(cl_lens, cl_order[k] * 4)), 3)
            k += 1

        k = 0
        while k < n_rle:
            rs := ptr_read_i32(ptr_add(rle_sym, k * 4))
            df_put_lsb(&w, ptr_read_i32(ptr_add(cl_rcod, rs * 4)), ptr_read_i32(ptr_add(cl_lens, rs * 4)))
            if rs == 16:
                df_put_lsb(&w, ptr_read_i32(ptr_add(rle_ex, k * 4)), 2)
            elif rs == 17:
                df_put_lsb(&w, ptr_read_i32(ptr_add(rle_ex, k * 4)), 3)
            elif rs == 18:
                df_put_lsb(&w, ptr_read_i32(ptr_add(rle_ex, k * 4)), 7)
            k += 1

        // Emit compressed tokens in O(1) per symbol
        mut ti := 0
        while ti < n_toks:
            sym := ptr_read_i32(ptr_add(tok_lit, ti * 4))
            df_put_lsb(&w, ptr_read_i32(ptr_add(lit_rcod, sym * 4)), ptr_read_i32(ptr_add(lit_lens, sym * 4)))
            if sym >= 257:
                li := sym - 257
                eb := l_ebits[li]
                if eb > 0:
                    df_put_lsb(&w, ptr_read_i32(ptr_add(tok_lex, ti * 4)), eb)
                dsym := ptr_read_i32(ptr_add(tok_dsym, ti * 4))
                df_put_lsb(&w, ptr_read_i32(ptr_add(dist_rcod, dsym * 4)), ptr_read_i32(ptr_add(dist_lens, dsym * 4)))
                deb := d_ebits[dsym]
                if deb > 0:
                    df_put_lsb(&w, ptr_read_i32(ptr_add(tok_dex, ti * 4)), deb)
            ti += 1

        // Emit EOB
        df_put_lsb(&w, ptr_read_i32(ptr_add(lit_rcod, 256 * 4)), ptr_read_i32(ptr_add(lit_lens, 256 * 4)))
        if pos >= n:
            break

    if w.bitcnt > 0:
        bin_push(&w.buf, w.bitbuf & 255)
    adler := adler32_bytes(raw.data, raw.len)
    bin_push_u32be(&w.buf, adler)

    mem_free(head)
    mem_free(prev)
    mem_free(tok_lit)
    mem_free(tok_lex)
    mem_free(tok_dsym)
    mem_free(tok_dex)
    mem_free(lit_freq)
    mem_free(dist_freq)
    mem_free(lit_lens)
    mem_free(lit_rcod)
    mem_free(dist_lens)
    mem_free(dist_rcod)
    mem_free(cl_freq)
    mem_free(cl_lens)
    mem_free(cl_rcod)
    mem_free(rle_sym)
    mem_free(rle_ex)
    return w.buf

fn enc_png_paeth(a: int, b: int, c: int) -> int:
    p := a + b - c
    pa := if p >= a: (p - a) else: (a - p)
    pb := if p >= b: (p - b) else: (b - p)
    pc := if p >= c: (p - c) else: (c - p)
    if pa <= pb and pa <= pc:
        return a
    if pb <= pc:
        return b
    return c

fn enc_png_buf(img: RawImage) -> BinBuf:
    w := img.width
    h := img.height
    use_alpha := if img.has_alpha != 0: true else: false
    bpp := if use_alpha: 4 else: 3
    color_type := if use_alpha: 6 else: 2

    row_bytes := w * bpp
    row_stride := 1 + row_bytes
    mut raw := bin_new(row_stride * h)
    raw.len = row_stride * h

    cur_row := mem_alloc(row_bytes)
    prev_row := mem_alloc(row_bytes)
    f0 := mem_alloc(row_bytes)
    f1 := mem_alloc(row_bytes)
    f2 := mem_alloc(row_bytes)
    f3 := mem_alloc(row_bytes)
    f4 := mem_alloc(row_bytes)
    mut x := 0
    while x < row_bytes:
        ptr_write_u8(ptr_add(prev_row, x), 0)
        x += 1

    mut y := 0
    while y < h:
        // Pack unfiltered RGB or RGBA row
        mut px := 0
        src_row := ptr_add(img.rgba, y * w * 4)
        while px < w:
            so := px * 4
            do := px * bpp
            ptr_write_u8(ptr_add(cur_row, do), ptr_read_u8(ptr_add(src_row, so)))
            ptr_write_u8(ptr_add(cur_row, do + 1), ptr_read_u8(ptr_add(src_row, so + 1)))
            ptr_write_u8(ptr_add(cur_row, do + 2), ptr_read_u8(ptr_add(src_row, so + 2)))
            if use_alpha:
                ptr_write_u8(ptr_add(cur_row, do + 3), ptr_read_u8(ptr_add(src_row, so + 3)))
            px += 1

        mut s0 := 0
        mut s1 := 0
        mut s2 := 0
        mut s3 := 0
        mut s4 := 0
        mut i := 0
        while i < row_bytes:
            cur := ptr_read_u8(ptr_add(cur_row, i)) & 255
            left := if i >= bpp: (ptr_read_u8(ptr_add(cur_row, i - bpp)) & 255) else: 0
            up := ptr_read_u8(ptr_add(prev_row, i)) & 255
            upleft := if i >= bpp: (ptr_read_u8(ptr_add(prev_row, i - bpp)) & 255) else: 0

            v0 := cur
            v1 := (cur - left) & 255
            v2 := (cur - up) & 255
            v3 := (cur - ((left + up) >> 1)) & 255
            v4 := (cur - enc_png_paeth(left, up, upleft)) & 255

            ptr_write_u8(ptr_add(f0, i), v0)
            ptr_write_u8(ptr_add(f1, i), v1)
            ptr_write_u8(ptr_add(f2, i), v2)
            ptr_write_u8(ptr_add(f3, i), v3)
            ptr_write_u8(ptr_add(f4, i), v4)

            s0 += if v0 < 128: v0 else: (256 - v0)
            s1 += if v1 < 128: v1 else: (256 - v1)
            s2 += if v2 < 128: v2 else: (256 - v2)
            s3 += if v3 < 128: v3 else: (256 - v3)
            s4 += if v4 < 128: v4 else: (256 - v4)
            i += 1

        mut best_f := 0
        mut best_s := s0
        mut best_p := f0
        if s1 < best_s:
            best_s = s1
            best_f = 1
            best_p = f1
        if s2 < best_s:
            best_s = s2
            best_f = 2
            best_p = f2
        if s3 < best_s:
            best_s = s3
            best_f = 3
            best_p = f3
        if s4 < best_s:
            best_f = 4
            best_p = f4

        dst := ptr_add(raw.data, y * row_stride)
        ptr_write_u8(dst, best_f)
        mem_copy(ptr_add(dst, 1), best_p, row_bytes)
        mem_copy(prev_row, cur_row, row_bytes)
        y += 1

    mem_free(cur_row)
    mem_free(prev_row)
    mem_free(f0)
    mem_free(f1)
    mem_free(f2)
    mem_free(f3)
    mem_free(f4)

    mut zdata := zlib_compress_dynamic(raw)
    bin_free(&raw)

    mut ihdr := bin_new(13)
    bin_push_u32be(&ihdr, w)
    bin_push_u32be(&ihdr, h)
    bin_push(&ihdr, 8)
    bin_push(&ihdr, color_type)
    bin_push(&ihdr, 0)
    bin_push(&ihdr, 0)
    bin_push(&ihdr, 0)

    mut out := bin_new(zdata.len + 128)
    bin_push(&out, 137)
    bin_push(&out, 80)
    bin_push(&out, 78)
    bin_push(&out, 71)
    bin_push(&out, 13)
    bin_push(&out, 10)
    bin_push(&out, 26)
    bin_push(&out, 10)
    png_push_chunk(&out, "IHDR", ihdr)
    png_push_chunk(&out, "IDAT", zdata)
    mut iend := bin_new(0)
    png_push_chunk(&out, "IEND", iend)

    bin_free(&ihdr)
    bin_free(&zdata)
    bin_free(&iend)
    return out

fn enc_write_png(img: RawImage, out_path: string) -> int:
    if img.ok == 0 or img.width <= 0 or img.height <= 0 or img.rgba == null:
        return 1
    mut b := enc_png_buf(img)
    ok := bin_write_file(b, out_path)
    bin_free(&b)
    return if ok: 0 else: 1
