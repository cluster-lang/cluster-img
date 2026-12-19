// Pure-Cluster Baseline JPEG Encoder (JFIF, 4:4:4 YCbCr, Standard Annex K Huffman, Quality 1..100).

import src.binbuf
import src.image

model JpgBw:
    buf: BinBuf
    bitbuf: int
    bitcnt: int

fn jpg_put_byte_stuffed(&w: JpgBw, b: int):
    v := b & 255
    bin_push(&w.buf, v)
    if v == 255:
        bin_push(&w.buf, 0)

fn jpg_put_bits(&w: JpgBw, bits: int, nbits: int):
    mut i := nbits - 1
    while i >= 0:
        w.bitbuf = (w.bitbuf << 1) | ((bits >> i) & 1)
        w.bitcnt += 1
        if w.bitcnt == 8:
            jpg_put_byte_stuffed(&w, w.bitbuf)
            w.bitbuf = 0
            w.bitcnt = 0
        i -= 1

fn jpg_flush_bits(&w: JpgBw):
    if w.bitcnt > 0:
        pad := 8 - w.bitcnt
        jpg_put_bits(&w, (1 << pad) - 1, pad)

fn jpg_bit_size(v: int) -> int:
    mut av := if v < 0: -v else: v
    mut n := 0
    while av > 0:
        n += 1
        av = av >> 1
    return n

fn jpg_encode_val(v: int, nbits: int) -> int:
    if v >= 0:
        return v
    return (1 << nbits) - 1 + v

fn jpg_build_huff_table(counts: vector[int], vals: vector[int], &codes: vector[int], &lens: vector[int]):
    mut i := 0
    while i < 256:
        codes.push(0)
        lens.push(0)
        i += 1
    mut code := 0
    mut k := 0
    mut bitlen := 1
    while bitlen <= 16:
        cnt := counts[bitlen - 1]
        mut j := 0
        while j < cnt:
            sym := vals[k]
            codes[sym] = code
            lens[sym] = bitlen
            code += 1
            k += 1
            j += 1
        code = code << 1
        bitlen += 1

fn jpg_emit_dht(&out: BinBuf, tc_th: int, counts: vector[int], vals: vector[int]):
    bin_push(&out, 255)
    bin_push(&out, 196)
    nvals := list_size(vals)
    bin_push_u16be(&out, 2 + 1 + 16 + nvals)
    bin_push(&out, tc_th)
    mut i := 0
    while i < 16:
        bin_push(&out, counts[i])
        i += 1
    i = 0
    while i < nvals:
        bin_push(&out, vals[i])
        i += 1

fn jpg_scale_qtable(base: vector[int], quality: int) -> vector[int]:
    q := if quality < 1: 1 else: (if quality > 100: 100 else: quality)
    scale := if q < 50: (5000 / q) else: (200 - 2 * q)
    mut out := vector[int]()
    mut i := 0
    while i < 64:
        mut v := (base[i] * scale + 50) / 100
        if v < 1:
            v = 1
        if v > 255:
            v = 255
        out.push(v)
        i += 1
    return out

fn jpg_emit_dqt(&out: BinBuf, id: int, qt: vector[int], zigzag: vector[int]):
    bin_push(&out, 255)
    bin_push(&out, 219)
    bin_push_u16be(&out, 67)
    bin_push(&out, id)
    mut i := 0
    while i < 64:
        bin_push(&out, qt[zigzag[i]])
        i += 1

// Fast IJG Loeffler 1D+1D integer FDCT on 8x8 level-shifted (-128..127) block, output rounded & quantized in zigzag order
fn jpg_fdct_block_ptr(blk: ptr, tmp: ptr, qt: ptr, zigzag: ptr, zz_out: ptr):
    // Row pass: CONST_BITS=13, PASS1_BITS=2
    mut r := 0
    while r < 8:
        ro := r * 8
        d0 := ptr_read_i32(ptr_add(blk, (ro + 0) * 4))
        d1 := ptr_read_i32(ptr_add(blk, (ro + 1) * 4))
        d2 := ptr_read_i32(ptr_add(blk, (ro + 2) * 4))
        d3 := ptr_read_i32(ptr_add(blk, (ro + 3) * 4))
        d4 := ptr_read_i32(ptr_add(blk, (ro + 4) * 4))
        d5 := ptr_read_i32(ptr_add(blk, (ro + 5) * 4))
        d6 := ptr_read_i32(ptr_add(blk, (ro + 6) * 4))
        d7 := ptr_read_i32(ptr_add(blk, (ro + 7) * 4))

        tmp0 := d0 + d7
        tmp7 := d0 - d7
        tmp1 := d1 + d6
        tmp6 := d1 - d6
        tmp2 := d2 + d5
        tmp5 := d2 - d5
        tmp3 := d3 + d4
        tmp4 := d3 - d4

        tmp10 := tmp0 + tmp3
        tmp13 := tmp0 - tmp3
        tmp11 := tmp1 + tmp2
        tmp12 := tmp1 - tmp2

        ptr_write_i32(ptr_add(tmp, (ro + 0) * 4), (tmp10 + tmp11) << 2)
        ptr_write_i32(ptr_add(tmp, (ro + 4) * 4), (tmp10 - tmp11) << 2)

        z1 := (tmp12 + tmp13) * 4433
        ptr_write_i32(ptr_add(tmp, (ro + 2) * 4), (z1 + tmp13 * 6270 + 1024) >> 11)
        ptr_write_i32(ptr_add(tmp, (ro + 6) * 4), (z1 + tmp12 * (-15137) + 1024) >> 11)

        oz1 := tmp4 + tmp7
        oz2 := tmp5 + tmp6
        oz3 := tmp4 + tmp6
        oz4 := tmp5 + tmp7
        oz5 := (oz3 + oz4) * 9633

        ot4 := tmp4 * 2446
        ot5 := tmp5 * 16819
        ot6 := tmp6 * 25172
        ot7 := tmp7 * 12299
        oz1 = oz1 * (-7373)
        oz2 = oz2 * (-20995)
        oz3 = oz3 * (-16069) + oz5
        oz4 = oz4 * (-3196) + oz5

        ptr_write_i32(ptr_add(tmp, (ro + 7) * 4), (ot4 + oz1 + oz3 + 1024) >> 11)
        ptr_write_i32(ptr_add(tmp, (ro + 5) * 4), (ot5 + oz2 + oz4 + 1024) >> 11)
        ptr_write_i32(ptr_add(tmp, (ro + 3) * 4), (ot6 + oz2 + oz3 + 1024) >> 11)
        ptr_write_i32(ptr_add(tmp, (ro + 1) * 4), (ot7 + oz1 + oz4 + 1024) >> 11)
        r += 1

    // Column pass: DESCALE by PASS1_BITS+3=5 (even) or CONST_BITS+PASS1_BITS+3=18 (trig)
    mut c := 0
    while c < 8:
        d0 := ptr_read_i32(ptr_add(tmp, (0 * 8 + c) * 4))
        d1 := ptr_read_i32(ptr_add(tmp, (1 * 8 + c) * 4))
        d2 := ptr_read_i32(ptr_add(tmp, (2 * 8 + c) * 4))
        d3 := ptr_read_i32(ptr_add(tmp, (3 * 8 + c) * 4))
        d4 := ptr_read_i32(ptr_add(tmp, (4 * 8 + c) * 4))
        d5 := ptr_read_i32(ptr_add(tmp, (5 * 8 + c) * 4))
        d6 := ptr_read_i32(ptr_add(tmp, (6 * 8 + c) * 4))
        d7 := ptr_read_i32(ptr_add(tmp, (7 * 8 + c) * 4))

        tmp0 := d0 + d7
        tmp7 := d0 - d7
        tmp1 := d1 + d6
        tmp6 := d1 - d6
        tmp2 := d2 + d5
        tmp5 := d2 - d5
        tmp3 := d3 + d4
        tmp4 := d3 - d4

        tmp10 := tmp0 + tmp3
        tmp13 := tmp0 - tmp3
        tmp11 := tmp1 + tmp2
        tmp12 := tmp1 - tmp2

        ptr_write_i32(ptr_add(tmp, (0 * 8 + c) * 4), (tmp10 + tmp11 + 16) >> 5)
        ptr_write_i32(ptr_add(tmp, (4 * 8 + c) * 4), (tmp10 - tmp11 + 16) >> 5)

        z1 := (tmp12 + tmp13) * 4433
        ptr_write_i32(ptr_add(tmp, (2 * 8 + c) * 4), (z1 + tmp13 * 6270 + 131072) >> 18)
        ptr_write_i32(ptr_add(tmp, (6 * 8 + c) * 4), (z1 + tmp12 * (-15137) + 131072) >> 18)

        oz1 := tmp4 + tmp7
        oz2 := tmp5 + tmp6
        oz3 := tmp4 + tmp6
        oz4 := tmp5 + tmp7
        oz5 := (oz3 + oz4) * 9633

        ot4 := tmp4 * 2446
        ot5 := tmp5 * 16819
        ot6 := tmp6 * 25172
        ot7 := tmp7 * 12299
        oz1 = oz1 * (-7373)
        oz2 = oz2 * (-20995)
        oz3 = oz3 * (-16069) + oz5
        oz4 = oz4 * (-3196) + oz5

        ptr_write_i32(ptr_add(tmp, (7 * 8 + c) * 4), (ot4 + oz1 + oz3 + 131072) >> 18)
        ptr_write_i32(ptr_add(tmp, (5 * 8 + c) * 4), (ot5 + oz2 + oz4 + 131072) >> 18)
        ptr_write_i32(ptr_add(tmp, (3 * 8 + c) * 4), (ot6 + oz2 + oz3 + 131072) >> 18)
        ptr_write_i32(ptr_add(tmp, (1 * 8 + c) * 4), (ot7 + oz1 + oz4 + 131072) >> 18)
        c += 1

    // Quantize & store in zigzag order
    mut i := 0
    while i < 64:
        zi := ptr_read_i32(ptr_add(zigzag, i * 4))
        val := ptr_read_i32(ptr_add(tmp, zi * 4))
        q := ptr_read_i32(ptr_add(qt, zi * 4))
        mut qv := 0
        if val >= 0:
            qv = (val + q / 2) / q
        else:
            qv = -(((-val) + q / 2) / q)
        ptr_write_i32(ptr_add(zz_out, i * 4), qv)
        i += 1

fn jpg_count_mcu_comp(zz: ptr, prev_dc: int, dc_freq: ptr, ac_freq: ptr) -> int:
    dc := ptr_read_i32(zz)
    diff := dc - prev_dc
    if diff == 0:
        ptr_write_i32(dc_freq, ptr_read_i32(dc_freq) + 1)
    else:
        nb := jpg_bit_size(diff)
        p := ptr_add(dc_freq, nb * 4)
        ptr_write_i32(p, ptr_read_i32(p) + 1)

    mut r := 0
    mut k := 1
    while k < 64:
        v := ptr_read_i32(ptr_add(zz, k * 4))
        if v == 0:
            r += 1
        else:
            while r >= 16:
                pz := ptr_add(ac_freq, 240 * 4)
                ptr_write_i32(pz, ptr_read_i32(pz) + 1)
                r -= 16
            nb := jpg_bit_size(v)
            sym := (r << 4) | nb
            ps := ptr_add(ac_freq, sym * 4)
            ptr_write_i32(ps, ptr_read_i32(ps) + 1)
            r = 0
        k += 1
    if r > 0:
        ptr_write_i32(ac_freq, ptr_read_i32(ac_freq) + 1)
    return dc

// Build optimal length-limited (<= 16 bits) JPEG Huffman counts & vals from 256-entry freq array
fn jpg_opt_huff(freq_in: ptr, &counts_out: vector[int], &vals_out: vector[int]):
    mut freq := vector[int]()
    mut codesize := vector[int]()
    mut others := vector[int]()
    mut i := 0
    while i < 257:
        if i < 256:
            freq.push(ptr_read_i32(ptr_add(freq_in, i * 4)))
        else:
            freq.push(1) // dummy symbol 256 prevents all-1s codeword
        codesize.push(0)
        others.push(-1)
        i += 1

    while true:
        mut c1 := -1
        mut v1 := 2147483647
        i = 0
        while i < 257:
            f := freq[i]
            if f > 0 and f <= v1:
                v1 = f
                c1 = i
            i += 1
        mut c2 := -1
        mut v2 := 2147483647
        i = 0
        while i < 257:
            if i != c1:
                f := freq[i]
                if f > 0 and f <= v2:
                    v2 = f
                    c2 = i
            i += 1
        if c2 < 0:
            break
        freq[c1] = freq[c1] + freq[c2]
        freq[c2] = 0
        codesize[c1] = codesize[c1] + 1
        while others[c1] >= 0:
            c1 = others[c1]
            codesize[c1] = codesize[c1] + 1
        others[c1] = c2
        codesize[c2] = codesize[c2] + 1
        while others[c2] >= 0:
            c2 = others[c2]
            codesize[c2] = codesize[c2] + 1

    mut bits := vector[int]()
    i = 0
    while i < 33:
        bits.push(0)
        i += 1
    i = 0
    while i < 257:
        if codesize[i] > 0:
            cs := if codesize[i] > 32: 32 else: codesize[i]
            bits[cs] = bits[cs] + 1
        i += 1

    // JPEG Annex K.2 length-limiting to 16 bits
    mut bl := 32
    while bl > 16:
        while bits[bl] > 0:
            mut j := bl - 2
            while bits[j] == 0:
                j -= 1
            bits[bl] = bits[bl] - 2
            bits[bl - 1] = bits[bl - 1] + 1
            bits[j + 1] = bits[j + 1] + 2
            bits[j] = bits[j] - 1
        bl -= 1

    // Remove dummy symbol 256 from the longest length
    mut max_b := 16
    while max_b > 0 and bits[max_b] == 0:
        max_b -= 1
    if max_b > 0:
        bits[max_b] = bits[max_b] - 1

    counts_out = vector[int]()
    i = 1
    while i <= 16:
        counts_out.push(bits[i])
        i += 1

    vals_out = vector[int]()
    mut l := 1
    while l <= 32:
        i = 0
        while i < 256:
            if codesize[i] == l:
                vals_out.push(i)
            i += 1
        l += 1

fn jpg_encode_mcu_comp_ptr(&w: JpgBw, zz: ptr, prev_dc: int, dc_c: vector[int], dc_l: vector[int], ac_c: vector[int], ac_l: vector[int]) -> int:
    dc := ptr_read_i32(zz)
    diff := dc - prev_dc
    if diff == 0:
        jpg_put_bits(&w, dc_c[0], dc_l[0])
    else:
        nb := jpg_bit_size(diff)
        jpg_put_bits(&w, dc_c[nb], dc_l[nb])
        jpg_put_bits(&w, jpg_encode_val(diff, nb), nb)

    mut r := 0
    mut k := 1
    while k < 64:
        v := ptr_read_i32(ptr_add(zz, k * 4))
        if v == 0:
            r += 1
        else:
            while r >= 16:
                jpg_put_bits(&w, ac_c[240], ac_l[240])
                r -= 16
            nb := jpg_bit_size(v)
            sym := (r << 4) | nb
            jpg_put_bits(&w, ac_c[sym], ac_l[sym])
            jpg_put_bits(&w, jpg_encode_val(v, nb), nb)
            r = 0
        k += 1
    if r > 0:
        jpg_put_bits(&w, ac_c[0], ac_l[0])
    return dc

fn enc_jpg_buf(img: RawImage, quality: int) -> BinBuf:
    zigzag := [
         0,  1,  8, 16,  9,  2,  3, 10,
        17, 24, 32, 25, 18, 11,  4,  5,
        12, 19, 26, 33, 40, 48, 41, 34,
        27, 20, 13,  6,  7, 14, 21, 28,
        35, 42, 49, 56, 57, 50, 43, 36,
        29, 22, 15, 23, 30, 37, 44, 51,
        58, 59, 52, 45, 38, 31, 39, 46,
        53, 60, 61, 54, 47, 55, 62, 63
    ]
    std_lum_qt := [
        16, 11, 10, 16,  24,  40,  51,  61,
        12, 12, 14, 19,  26,  58,  60,  55,
        14, 13, 16, 24,  40,  57,  69,  56,
        14, 17, 22, 29,  51,  87,  80,  62,
        18, 22, 37, 56,  68, 109, 103,  77,
        24, 35, 55, 64,  81, 104, 113,  92,
        49, 64, 78, 87, 103, 121, 120, 101,
        72, 92, 95, 98, 112, 100, 103,  99
    ]
    std_chr_qt := [
        17, 18, 24, 47, 99, 99, 99, 99,
        18, 21, 26, 66, 99, 99, 99, 99,
        24, 26, 56, 99, 99, 99, 99, 99,
        47, 66, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99,
        99, 99, 99, 99, 99, 99, 99, 99
    ]
    // cos((2x+1)*u*pi/16) * 4096
    cos_tbl := [
         4096,  4096,  4096,  4096,  4096,  4096,  4096,  4096,
         4017,  3406,  2276,   799,  -799, -2276, -3406, -4017,
         3784,  1567, -1567, -3784, -3784, -1567,  1567,  3784,
         3406,  -799, -4017, -2276,  2276,  4017,   799, -3406,
         2896, -2896, -2896,  2896,  2896, -2896, -2896,  2896,
         2276, -4017,   799,  3406, -3406,  -799,  4017, -2276,
         1567, -3784,  3784, -1567, -1567,  3784, -3784,  1567,
          799, -2276,  3406, -4017,  4017, -3406,  2276,  -799
    ]

    dc_lum_cnt := [0, 1, 5, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0, 0, 0]
    dc_lum_val := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]
    dc_chr_cnt := [0, 3, 1, 1, 1, 1, 1, 1, 1, 1, 1, 0, 0, 0, 0, 0]
    dc_chr_val := [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11]

    ac_lum_cnt := [0, 2, 1, 3, 3, 2, 4, 3, 5, 5, 4, 4, 0, 0, 1, 125]
    ac_lum_val := [
        1, 2, 3, 0, 4, 17, 5, 18, 33, 49, 65, 6, 19, 81, 97, 7,
        34, 113, 20, 50, 129, 145, 161, 8, 35, 66, 177, 193, 21, 82, 209, 240,
        36, 51, 98, 114, 130, 9, 10, 22, 23, 24, 25, 26, 37, 38, 39, 40,
        41, 42, 52, 53, 54, 55, 56, 57, 58, 67, 68, 69, 70, 71, 72, 73,
        74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104, 105,
        106, 115, 116, 117, 118, 119, 120, 121, 122, 131, 132, 133, 134, 135, 136, 137,
        138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, 164, 165, 166, 167,
        168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195, 196, 197,
        198, 199, 200, 201, 202, 210, 211, 212, 213, 214, 215, 216, 217, 218, 225, 226,
        227, 228, 229, 230, 231, 232, 233, 234, 241, 242, 243, 244, 245, 246, 247, 248,
        249, 250
    ]

    ac_chr_cnt := [0, 2, 1, 2, 4, 4, 3, 4, 7, 5, 4, 4, 0, 1, 2, 119]
    ac_chr_val := [
        0, 1, 2, 3, 17, 4, 5, 33, 49, 6, 18, 65, 81, 7, 97, 113,
        19, 34, 50, 129, 8, 20, 66, 145, 161, 177, 193, 9, 35, 51, 82, 240,
        21, 98, 114, 209, 10, 22, 36, 52, 225, 37, 241, 23, 24, 25, 26, 38,
        39, 40, 41, 42, 53, 54, 55, 56, 57, 58, 67, 68, 69, 70, 71, 72,
        73, 74, 83, 84, 85, 86, 87, 88, 89, 90, 99, 100, 101, 102, 103, 104,
        105, 106, 115, 116, 117, 118, 119, 120, 121, 122, 130, 131, 132, 133, 134, 135,
        136, 137, 138, 146, 147, 148, 149, 150, 151, 152, 153, 154, 162, 163, 164, 165,
        166, 167, 168, 169, 170, 178, 179, 180, 181, 182, 183, 184, 185, 186, 194, 195,
        196, 197, 198, 199, 200, 201, 202, 210, 211, 212, 213, 214, 215, 216, 217, 218,
        226, 227, 228, 229, 230, 231, 232, 233, 234, 242, 243, 244, 245, 246, 247, 248,
        249, 250
    ]

    mut dc_lum_c := vector[int]()
    mut dc_lum_l := vector[int]()
    mut dc_chr_c := vector[int]()
    mut dc_chr_l := vector[int]()
    mut ac_lum_c := vector[int]()
    mut ac_lum_l := vector[int]()
    mut ac_chr_c := vector[int]()
    mut ac_chr_l := vector[int]()
    jpg_build_huff_table(dc_lum_cnt, dc_lum_val, &dc_lum_c, &dc_lum_l)
    jpg_build_huff_table(dc_chr_cnt, dc_chr_val, &dc_chr_c, &dc_chr_l)
    jpg_build_huff_table(ac_lum_cnt, ac_lum_val, &ac_lum_c, &ac_lum_l)
    jpg_build_huff_table(ac_chr_cnt, ac_chr_val, &ac_chr_c, &ac_chr_l)

    lum_qt := jpg_scale_qtable(std_lum_qt, quality)
    chr_qt := jpg_scale_qtable(std_chr_qt, quality)

    w := img.width
    h := img.height
    mut out := bin_new(w * h + 2048)

    // SOI
    bin_push(&out, 255)
    bin_push(&out, 216)

    // APP0 JFIF
    bin_push(&out, 255)
    bin_push(&out, 224)
    bin_push_u16be(&out, 16)
    bin_push_str(&out, "JFIF")
    bin_push(&out, 0)
    bin_push(&out, 1)
    bin_push(&out, 1)
    bin_push(&out, 0)
    bin_push_u16be(&out, 1)
    bin_push_u16be(&out, 1)
    bin_push(&out, 0)
    bin_push(&out, 0)

    // DQT
    jpg_emit_dqt(&out, 0, lum_qt, zigzag)
    jpg_emit_dqt(&out, 1, chr_qt, zigzag)

    // SOF0 (4:2:0)
    bin_push(&out, 255)
    bin_push(&out, 192)
    bin_push_u16be(&out, 17)
    bin_push(&out, 8)
    bin_push_u16be(&out, h)
    bin_push_u16be(&out, w)
    bin_push(&out, 3)
    bin_push(&out, 1)
    bin_push(&out, 34) // 2x2
    bin_push(&out, 0)
    bin_push(&out, 2)
    bin_push(&out, 17) // 1x1
    bin_push(&out, 1)
    bin_push(&out, 3)
    bin_push(&out, 17) // 1x1
    bin_push(&out, 1)

    // Copy zigzag & scaled QTs into raw ptrs for inner-loop speed
    zz_ptr := mem_alloc(64 * 4)
    lqt_ptr := mem_alloc(64 * 4)
    cqt_ptr := mem_alloc(64 * 4)
    mut idx := 0
    while idx < 64:
        ptr_write_i32(ptr_add(zz_ptr, idx * 4), zigzag[idx])
        ptr_write_i32(ptr_add(lqt_ptr, idx * 4), lum_qt[idx])
        ptr_write_i32(ptr_add(cqt_ptr, idx * 4), chr_qt[idx])
        idx += 1

    mcu_w := (w + 15) / 16
    mcu_h := (h + 15) / 16
    total_mcus := mcu_w * mcu_h
    // 6 blocks per MCU (Y00, Y01, Y10, Y11, Cb, Cr) * 64 i32s
    zz_all := mem_alloc(total_mcus * 384 * 4)
    tmp_blk := mem_alloc(64 * 4)
    by00 := mem_alloc(64 * 4)
    by01 := mem_alloc(64 * 4)
    by10 := mem_alloc(64 * 4)
    by11 := mem_alloc(64 * 4)
    bcb := mem_alloc(64 * 4)
    bcr := mem_alloc(64 * 4)

    dc_lum_freq := mem_alloc(256 * 4)
    ac_lum_freq := mem_alloc(256 * 4)
    dc_chr_freq := mem_alloc(256 * 4)
    ac_chr_freq := mem_alloc(256 * 4)
    idx = 0
    while idx < 256:
        ptr_write_i32(ptr_add(dc_lum_freq, idx * 4), 0)
        ptr_write_i32(ptr_add(ac_lum_freq, idx * 4), 0)
        ptr_write_i32(ptr_add(dc_chr_freq, idx * 4), 0)
        ptr_write_i32(ptr_add(ac_chr_freq, idx * 4), 0)
        idx += 1

    mut prev_y := 0
    mut prev_cb := 0
    mut prev_cr := 0
    mut mcu_idx := 0

    mut mcy := 0
    while mcy < mcu_h:
        py := mcy * 16
        mut mcx := 0
        while mcx < mcu_w:
            px := mcx * 16
            // Sample 16x16 MCU: 4 Y blocks + 2x2 averaged Cb/Cr blocks
            mut cy := 0
            while cy < 8:
                sy0 := if (py + cy * 2) < h: (py + cy * 2) else: (h - 1)
                sy1 := if (py + cy * 2 + 1) < h: (py + cy * 2 + 1) else: (h - 1)
                row0 := ptr_add(img.rgba, sy0 * w * 4)
                row1 := ptr_add(img.rgba, sy1 * w * 4)
                mut cx := 0
                while cx < 8:
                    sx0 := if (px + cx * 2) < w: (px + cx * 2) else: (w - 1)
                    sx1 := if (px + cx * 2 + 1) < w: (px + cx * 2 + 1) else: (w - 1)
                    p00 := ptr_add(row0, sx0 * 4)
                    p01 := ptr_add(row0, sx1 * 4)
                    p10 := ptr_add(row1, sx0 * 4)
                    p11 := ptr_add(row1, sx1 * 4)

                    r00 := ptr_read_u8(p00) & 255
                    g00 := ptr_read_u8(ptr_add(p00, 1)) & 255
                    b00 := ptr_read_u8(ptr_add(p00, 2)) & 255
                    r01 := ptr_read_u8(p01) & 255
                    g01 := ptr_read_u8(ptr_add(p01, 1)) & 255
                    b01 := ptr_read_u8(ptr_add(p01, 2)) & 255
                    r10 := ptr_read_u8(p10) & 255
                    g10 := ptr_read_u8(ptr_add(p10, 1)) & 255
                    b10 := ptr_read_u8(ptr_add(p10, 2)) & 255
                    r11 := ptr_read_u8(p11) & 255
                    g11 := ptr_read_u8(ptr_add(p11, 1)) & 255
                    b11 := ptr_read_u8(ptr_add(p11, 2)) & 255

                    y00 := ((77 * r00 + 150 * g00 + 29 * b00 + 128) >> 8) - 128
                    y01 := ((77 * r01 + 150 * g01 + 29 * b01 + 128) >> 8) - 128
                    y10 := ((77 * r10 + 150 * g10 + 29 * b10 + 128) >> 8) - 128
                    y11 := ((77 * r11 + 150 * g11 + 29 * b11 + 128) >> 8) - 128

                    // Store into Y00, Y01, Y10, Y11 8x8 blocks
                    lx := cx * 2
                    ly := cy * 2
                    if lx < 8 and ly < 8:
                        ptr_write_i32(ptr_add(by00, (ly * 8 + lx) * 4), y00)
                        ptr_write_i32(ptr_add(by00, (ly * 8 + lx + 1) * 4), y01)
                        ptr_write_i32(ptr_add(by00, ((ly + 1) * 8 + lx) * 4), y10)
                        ptr_write_i32(ptr_add(by00, ((ly + 1) * 8 + lx + 1) * 4), y11)
                    elif lx >= 8 and ly < 8:
                        ptr_write_i32(ptr_add(by01, (ly * 8 + (lx - 8)) * 4), y00)
                        ptr_write_i32(ptr_add(by01, (ly * 8 + (lx - 7)) * 4), y01)
                        ptr_write_i32(ptr_add(by01, ((ly + 1) * 8 + (lx - 8)) * 4), y10)
                        ptr_write_i32(ptr_add(by01, ((ly + 1) * 8 + (lx - 7)) * 4), y11)
                    elif lx < 8 and ly >= 8:
                        ptr_write_i32(ptr_add(by10, ((ly - 8) * 8 + lx) * 4), y00)
                        ptr_write_i32(ptr_add(by10, ((ly - 8) * 8 + lx + 1) * 4), y01)
                        ptr_write_i32(ptr_add(by10, ((ly - 7) * 8 + lx) * 4), y10)
                        ptr_write_i32(ptr_add(by10, ((ly - 7) * 8 + lx + 1) * 4), y11)
                    else:
                        ptr_write_i32(ptr_add(by11, ((ly - 8) * 8 + (lx - 8)) * 4), y00)
                        ptr_write_i32(ptr_add(by11, ((ly - 8) * 8 + (lx - 7)) * 4), y01)
                        ptr_write_i32(ptr_add(by11, ((ly - 7) * 8 + (lx - 8)) * 4), y10)
                        ptr_write_i32(ptr_add(by11, ((ly - 7) * 8 + (lx - 7)) * 4), y11)

                    ra := (r00 + r01 + r10 + r11 + 2) >> 2
                    ga := (g00 + g01 + g10 + g11 + 2) >> 2
                    ba := (b00 + b01 + b10 + b11 + 2) >> 2
                    cbv := ((-43 * ra - 85 * ga + 128 * ba + 128) >> 8)
                    crv := ((128 * ra - 107 * ga - 21 * ba + 128) >> 8)
                    ci := (cy * 8 + cx) * 4
                    ptr_write_i32(ptr_add(bcb, ci), cbv)
                    ptr_write_i32(ptr_add(bcr, ci), crv)
                    cx += 1
                cy += 1

            base_zz := ptr_add(zz_all, mcu_idx * 384 * 4)
            z0 := base_zz
            z1 := ptr_add(base_zz, 64 * 4)
            z2 := ptr_add(base_zz, 128 * 4)
            z3 := ptr_add(base_zz, 192 * 4)
            z4 := ptr_add(base_zz, 256 * 4)
            z5 := ptr_add(base_zz, 320 * 4)

            jpg_fdct_block_ptr(by00, tmp_blk, lqt_ptr, zz_ptr, z0)
            jpg_fdct_block_ptr(by01, tmp_blk, lqt_ptr, zz_ptr, z1)
            jpg_fdct_block_ptr(by10, tmp_blk, lqt_ptr, zz_ptr, z2)
            jpg_fdct_block_ptr(by11, tmp_blk, lqt_ptr, zz_ptr, z3)
            jpg_fdct_block_ptr(bcb, tmp_blk, cqt_ptr, zz_ptr, z4)
            jpg_fdct_block_ptr(bcr, tmp_blk, cqt_ptr, zz_ptr, z5)

            prev_y = jpg_count_mcu_comp(z0, prev_y, dc_lum_freq, ac_lum_freq)
            prev_y = jpg_count_mcu_comp(z1, prev_y, dc_lum_freq, ac_lum_freq)
            prev_y = jpg_count_mcu_comp(z2, prev_y, dc_lum_freq, ac_lum_freq)
            prev_y = jpg_count_mcu_comp(z3, prev_y, dc_lum_freq, ac_lum_freq)
            prev_cb = jpg_count_mcu_comp(z4, prev_cb, dc_chr_freq, ac_chr_freq)
            prev_cr = jpg_count_mcu_comp(z5, prev_cr, dc_chr_freq, ac_chr_freq)

            mcu_idx += 1
            mcx += 1
        mcy += 1

    // Build optimal 2-pass Huffman tables
    jpg_opt_huff(dc_lum_freq, &dc_lum_cnt, &dc_lum_val)
    jpg_opt_huff(ac_lum_freq, &ac_lum_cnt, &ac_lum_val)
    jpg_opt_huff(dc_chr_freq, &dc_chr_cnt, &dc_chr_val)
    jpg_opt_huff(ac_chr_freq, &ac_chr_cnt, &ac_chr_val)
    jpg_build_huff_table(dc_lum_cnt, dc_lum_val, &dc_lum_c, &dc_lum_l)
    jpg_build_huff_table(dc_chr_cnt, dc_chr_val, &dc_chr_c, &dc_chr_l)
    jpg_build_huff_table(ac_lum_cnt, ac_lum_val, &ac_lum_c, &ac_lum_l)
    jpg_build_huff_table(ac_chr_cnt, ac_chr_val, &ac_chr_c, &ac_chr_l)

    // DHT
    jpg_emit_dht(&out, 0, dc_lum_cnt, dc_lum_val)
    jpg_emit_dht(&out, 16, ac_lum_cnt, ac_lum_val)
    jpg_emit_dht(&out, 1, dc_chr_cnt, dc_chr_val)
    jpg_emit_dht(&out, 17, ac_chr_cnt, ac_chr_val)

    // SOS
    bin_push(&out, 255)
    bin_push(&out, 218)
    bin_push_u16be(&out, 12)
    bin_push(&out, 3)
    bin_push(&out, 1)
    bin_push(&out, 0)
    bin_push(&out, 2)
    bin_push(&out, 17)
    bin_push(&out, 3)
    bin_push(&out, 17)
    bin_push(&out, 0)
    bin_push(&out, 63)
    bin_push(&out, 0)

    mut bw := JpgBw(buf: out, bitbuf: 0, bitcnt: 0)
    prev_y = 0
    prev_cb = 0
    prev_cr = 0
    mut m := 0
    while m < total_mcus:
        base_zz := ptr_add(zz_all, m * 384 * 4)
        prev_y = jpg_encode_mcu_comp_ptr(&bw, base_zz, prev_y, dc_lum_c, dc_lum_l, ac_lum_c, ac_lum_l)
        prev_y = jpg_encode_mcu_comp_ptr(&bw, ptr_add(base_zz, 64 * 4), prev_y, dc_lum_c, dc_lum_l, ac_lum_c, ac_lum_l)
        prev_y = jpg_encode_mcu_comp_ptr(&bw, ptr_add(base_zz, 128 * 4), prev_y, dc_lum_c, dc_lum_l, ac_lum_c, ac_lum_l)
        prev_y = jpg_encode_mcu_comp_ptr(&bw, ptr_add(base_zz, 192 * 4), prev_y, dc_lum_c, dc_lum_l, ac_lum_c, ac_lum_l)
        prev_cb = jpg_encode_mcu_comp_ptr(&bw, ptr_add(base_zz, 256 * 4), prev_cb, dc_chr_c, dc_chr_l, ac_chr_c, ac_chr_l)
        prev_cr = jpg_encode_mcu_comp_ptr(&bw, ptr_add(base_zz, 320 * 4), prev_cr, dc_chr_c, dc_chr_l, ac_chr_c, ac_chr_l)
        m += 1

    mem_free(zz_ptr)
    mem_free(lqt_ptr)
    mem_free(cqt_ptr)
    mem_free(zz_all)
    mem_free(tmp_blk)
    mem_free(by00)
    mem_free(by01)
    mem_free(by10)
    mem_free(by11)
    mem_free(bcb)
    mem_free(bcr)
    mem_free(dc_lum_freq)
    mem_free(ac_lum_freq)
    mem_free(dc_chr_freq)
    mem_free(ac_chr_freq)

    jpg_flush_bits(&bw)
    // EOI
    bin_push(&bw.buf, 255)
    bin_push(&bw.buf, 217)
    return bw.buf

fn enc_write_jpg(img: RawImage, out_path: string, quality: int) -> int:
    if img.ok == 0 or img.width <= 0 or img.height <= 0 or img.rgba == null:
        return 1
    mut b := enc_jpg_buf(img, quality)
    ok := bin_write_file(b, out_path)
    bin_free(&b)
    return if ok: 0 else: 1
