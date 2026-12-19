// Pure-Cluster Lossy VP8 (RFC 6386) Keyframe Encoder.

import "src/image.cl"
import "src/vp8_common.cl"

fn vp8e_pred_block(plane: ptr, stride: int, x0: int, y0: int, mode: int, sz: int, out_pred: ptr):
    if mode == 0:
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
                ptr_write_u8(ptr_add(out_pred, y * sz + x), dc)
                x = x + 1
            y = y + 1
    elif mode == 1:
        y := 0
        while y < sz:
            x := 0
            while x < sz:
                v := 127
                if y0 > 0:
                    v = ptr_read_u8(ptr_add(plane, (y0 - 1) * stride + x0 + x))
                ptr_write_u8(ptr_add(out_pred, y * sz + x), v)
                x = x + 1
            y = y + 1
    elif mode == 2:
        y := 0
        while y < sz:
            v := 129
            if x0 > 0:
                v = ptr_read_u8(ptr_add(plane, (y0 + y) * stride + x0 - 1))
            x := 0
            while x < sz:
                ptr_write_u8(ptr_add(out_pred, y * sz + x), v)
                x = x + 1
            y = y + 1
    else:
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
                ptr_write_u8(ptr_add(out_pred, y * sz + x), img_clamp8(left + above - tl))
                x = x + 1
            y = y + 1

fn vp8e_best_mode(src: ptr, recon: ptr, stride: int, x0: int, y0: int, sz: int, tmp_pred: ptr, best_pred: ptr) -> int:
    best_m := 0
    best_sad := 2147483647
    m := 0
    while m < 4:
        vp8e_pred_block(recon, stride, x0, y0, m, sz, tmp_pred)
        sad := 0
        y := 0
        while y < sz:
            s_row := (y0 + y) * stride + x0
            p_row := y * sz
            x := 0
            while x < sz:
                d := ptr_read_u8(ptr_add(src, s_row + x)) - ptr_read_u8(ptr_add(tmp_pred, p_row + x))
                if d < 0:
                    d = -d
                sad = sad + d
                x = x + 1
            y = y + 1
        if sad < best_sad:
            best_sad = sad
            best_m = m
            bi := 0
            tot := sz * sz
            while bi < tot:
                ptr_write_u8(ptr_add(best_pred, bi), ptr_read_u8(ptr_add(tmp_pred, bi)))
                bi = bi + 1
        m = m + 1
    return best_m

fn vp8e_avg2(a: int, b: int) -> int:
    return (a + b + 1) >> 1

fn vp8e_avg3(a: int, b: int, c: int) -> int:
    return (a + 2 * b + c + 2) >> 2

fn vp8e_pred4x4(plane: ptr, stride: int, x0: int, y0: int, ar_y: int, mode: int, out_p: ptr):
    // Above a0..a7 and Top-Left tl, Left l0..l3
    a0 := 127
    a1 := 127
    a2 := 127
    a3 := 127
    a4 := 127
    a5 := 127
    a6 := 127
    a7 := 127
    tl := 127
    if y0 > 0:
        row_a := (y0 - 1) * stride
        a0 = ptr_read_u8(ptr_add(plane, row_a + x0))
        a1 = ptr_read_u8(ptr_add(plane, row_a + x0 + 1))
        a2 = ptr_read_u8(ptr_add(plane, row_a + x0 + 2))
        a3 = ptr_read_u8(ptr_add(plane, row_a + x0 + 3))
        if x0 + 4 < stride and ar_y >= 0:
            row_ar := ar_y * stride
            a4 = ptr_read_u8(ptr_add(plane, row_ar + x0 + 4))
            a5 = ptr_read_u8(ptr_add(plane, row_ar + x0 + 5))
            a6 = ptr_read_u8(ptr_add(plane, row_ar + x0 + 6))
            a7 = ptr_read_u8(ptr_add(plane, row_ar + x0 + 7))
        elif ar_y >= 0:
            a4 = a3
            a5 = a3
            a6 = a3
            a7 = a3
        if x0 > 0:
            tl = ptr_read_u8(ptr_add(plane, row_a + x0 - 1))
        else:
            tl = 129
    elif x0 > 0:
        tl = 127
    l0 := 129
    l1 := 129
    l2 := 129
    l3 := 129
    if x0 > 0:
        l0 = ptr_read_u8(ptr_add(plane, y0 * stride + x0 - 1))
        l1 = ptr_read_u8(ptr_add(plane, (y0 + 1) * stride + x0 - 1))
        l2 = ptr_read_u8(ptr_add(plane, (y0 + 2) * stride + x0 - 1))
        l3 = ptr_read_u8(ptr_add(plane, (y0 + 3) * stride + x0 - 1))

    if mode == 0:
        // B_DC_PRED
        dc := (a0 + a1 + a2 + a3 + l0 + l1 + l2 + l3 + 4) >> 3
        i := 0
        while i < 16:
            ptr_write_u8(ptr_add(out_p, i), dc)
            i = i + 1
    elif mode == 1:
        // B_TM_PRED
        aa := [a0, a1, a2, a3]
        ll := [l0, l1, l2, l3]
        y := 0
        while y < 4:
            x := 0
            while x < 4:
                ptr_write_u8(ptr_add(out_p, y * 4 + x), img_clamp8(ll[(y)] + aa[(x)] - tl))
                x = x + 1
            y = y + 1
    elif mode == 2:
        // B_VE_PRED
        v0 := vp8e_avg3(tl, a0, a1)
        v1 := vp8e_avg3(a0, a1, a2)
        v2 := vp8e_avg3(a1, a2, a3)
        v3 := vp8e_avg3(a2, a3, a4)
        y := 0
        while y < 4:
            ptr_write_u8(ptr_add(out_p, y * 4 + 0), v0)
            ptr_write_u8(ptr_add(out_p, y * 4 + 1), v1)
            ptr_write_u8(ptr_add(out_p, y * 4 + 2), v2)
            ptr_write_u8(ptr_add(out_p, y * 4 + 3), v3)
            y = y + 1
    elif mode == 3:
        // B_HE_PRED
        h0 := vp8e_avg3(tl, l0, l1)
        h1 := vp8e_avg3(l0, l1, l2)
        h2 := vp8e_avg3(l1, l2, l3)
        h3 := vp8e_avg3(l2, l3, l3)
        x := 0
        while x < 4:
            ptr_write_u8(ptr_add(out_p, 0 + x), h0)
            ptr_write_u8(ptr_add(out_p, 4 + x), h1)
            ptr_write_u8(ptr_add(out_p, 8 + x), h2)
            ptr_write_u8(ptr_add(out_p, 12 + x), h3)
            x = x + 1
    elif mode == 4:
        // B_LD_PRED
        ptr_write_u8(ptr_add(out_p, 0), vp8e_avg3(a0, a1, a2))
        d1 := vp8e_avg3(a1, a2, a3)
        d2 := vp8e_avg3(a2, a3, a4)
        d3 := vp8e_avg3(a3, a4, a5)
        d4 := vp8e_avg3(a4, a5, a6)
        d5 := vp8e_avg3(a5, a6, a7)
        d6 := vp8e_avg3(a6, a7, a7)
        ptr_write_u8(ptr_add(out_p, 1), d1)
        ptr_write_u8(ptr_add(out_p, 4), d1)
        ptr_write_u8(ptr_add(out_p, 2), d2)
        ptr_write_u8(ptr_add(out_p, 5), d2)
        ptr_write_u8(ptr_add(out_p, 8), d2)
        ptr_write_u8(ptr_add(out_p, 3), d3)
        ptr_write_u8(ptr_add(out_p, 6), d3)
        ptr_write_u8(ptr_add(out_p, 9), d3)
        ptr_write_u8(ptr_add(out_p, 12), d3)
        ptr_write_u8(ptr_add(out_p, 7), d4)
        ptr_write_u8(ptr_add(out_p, 10), d4)
        ptr_write_u8(ptr_add(out_p, 13), d4)
        ptr_write_u8(ptr_add(out_p, 11), d5)
        ptr_write_u8(ptr_add(out_p, 14), d5)
        ptr_write_u8(ptr_add(out_p, 15), d6)
    elif mode == 5:
        // B_RD_PRED
        m3 := vp8e_avg3(l3, l2, l1)
        m2 := vp8e_avg3(l2, l1, l0)
        m1 := vp8e_avg3(l1, l0, tl)
        z0 := vp8e_avg3(l0, tl, a0)
        p1 := vp8e_avg3(tl, a0, a1)
        p2 := vp8e_avg3(a0, a1, a2)
        p3 := vp8e_avg3(a1, a2, a3)
        ptr_write_u8(ptr_add(out_p, 12), m3)
        ptr_write_u8(ptr_add(out_p, 8), m2)
        ptr_write_u8(ptr_add(out_p, 13), m2)
        ptr_write_u8(ptr_add(out_p, 4), m1)
        ptr_write_u8(ptr_add(out_p, 9), m1)
        ptr_write_u8(ptr_add(out_p, 14), m1)
        ptr_write_u8(ptr_add(out_p, 0), z0)
        ptr_write_u8(ptr_add(out_p, 5), z0)
        ptr_write_u8(ptr_add(out_p, 10), z0)
        ptr_write_u8(ptr_add(out_p, 15), z0)
        ptr_write_u8(ptr_add(out_p, 1), p1)
        ptr_write_u8(ptr_add(out_p, 6), p1)
        ptr_write_u8(ptr_add(out_p, 11), p1)
        ptr_write_u8(ptr_add(out_p, 2), p2)
        ptr_write_u8(ptr_add(out_p, 7), p2)
        ptr_write_u8(ptr_add(out_p, 3), p3)
    elif mode == 6:
        // B_VR_PRED
        a := vp8e_avg2(tl, a0)
        b := vp8e_avg2(a0, a1)
        c := vp8e_avg2(a1, a2)
        d := vp8e_avg2(a2, a3)
        e := vp8e_avg3(l1, l0, tl)
        f := vp8e_avg3(l0, tl, a0)
        g := vp8e_avg3(tl, a0, a1)
        h := vp8e_avg3(a0, a1, a2)
        i := vp8e_avg3(a1, a2, a3)
        j := vp8e_avg3(l2, l1, l0)
        ptr_write_u8(ptr_add(out_p, 0), a)
        ptr_write_u8(ptr_add(out_p, 5), a)
        ptr_write_u8(ptr_add(out_p, 1), b)
        ptr_write_u8(ptr_add(out_p, 6), b)
        ptr_write_u8(ptr_add(out_p, 2), c)
        ptr_write_u8(ptr_add(out_p, 7), c)
        ptr_write_u8(ptr_add(out_p, 3), d)
        ptr_write_u8(ptr_add(out_p, 4), f)
        ptr_write_u8(ptr_add(out_p, 9), f)
        ptr_write_u8(ptr_add(out_p, 14), a)
        ptr_write_u8(ptr_add(out_p, 10), g)
        ptr_write_u8(ptr_add(out_p, 15), b)
        ptr_write_u8(ptr_add(out_p, 11), h)
        ptr_write_u8(ptr_add(out_p, 8), e)
        ptr_write_u8(ptr_add(out_p, 13), e)
        ptr_write_u8(ptr_add(out_p, 12), j)
        // Fix [3,2] and [3,3] per RFC 6386 Section 12.3: [2,1]=g, [3,2]=g, [2,2]=h, [3,3]=h
        ptr_write_u8(ptr_add(out_p, 14), g)
        ptr_write_u8(ptr_add(out_p, 15), h)
        // [1,1]=f? Wait RFC: row0=(a,b,c,d), row1=(f,g,h,i), row2=(e,a,b,c), row3=(j,f,g,h)
        ptr_write_u8(ptr_add(out_p, 5), g)
        ptr_write_u8(ptr_add(out_p, 6), h)
        ptr_write_u8(ptr_add(out_p, 7), i)
        ptr_write_u8(ptr_add(out_p, 9), a)
        ptr_write_u8(ptr_add(out_p, 10), b)
        ptr_write_u8(ptr_add(out_p, 11), c)
        ptr_write_u8(ptr_add(out_p, 13), f)
    elif mode == 7:
        // B_VL_PRED
        ptr_write_u8(ptr_add(out_p, 0), vp8e_avg2(a0, a1))
        ptr_write_u8(ptr_add(out_p, 1), vp8e_avg2(a1, a2))
        ptr_write_u8(ptr_add(out_p, 2), vp8e_avg2(a2, a3))
        ptr_write_u8(ptr_add(out_p, 3), vp8e_avg2(a3, a4))
        ptr_write_u8(ptr_add(out_p, 4), vp8e_avg3(a0, a1, a2))
        ptr_write_u8(ptr_add(out_p, 5), vp8e_avg3(a1, a2, a3))
        ptr_write_u8(ptr_add(out_p, 6), vp8e_avg3(a2, a3, a4))
        ptr_write_u8(ptr_add(out_p, 7), vp8e_avg3(a3, a4, a5))
        ptr_write_u8(ptr_add(out_p, 8), vp8e_avg2(a1, a2))
        ptr_write_u8(ptr_add(out_p, 9), vp8e_avg2(a2, a3))
        ptr_write_u8(ptr_add(out_p, 10), vp8e_avg2(a3, a4))
        ptr_write_u8(ptr_add(out_p, 11), vp8e_avg2(a4, a5))
        ptr_write_u8(ptr_add(out_p, 12), vp8e_avg3(a1, a2, a3))
        ptr_write_u8(ptr_add(out_p, 13), vp8e_avg3(a2, a3, a4))
        ptr_write_u8(ptr_add(out_p, 14), vp8e_avg3(a3, a4, a5))
        ptr_write_u8(ptr_add(out_p, 15), vp8e_avg3(a4, a5, a6))
    elif mode == 8:
        // B_HD_PRED
        a := vp8e_avg2(tl, l0)
        b := vp8e_avg2(l0, l1)
        c := vp8e_avg2(l1, l2)
        d := vp8e_avg2(l2, l3)
        e := vp8e_avg3(l0, tl, a0)
        f := vp8e_avg3(tl, a0, a1)
        g := vp8e_avg3(a0, a1, a2)
        h := vp8e_avg3(l1, l0, tl)
        i := vp8e_avg3(l2, l1, l0)
        j := vp8e_avg3(l3, l2, l1)
        ptr_write_u8(ptr_add(out_p, 0), a)
        ptr_write_u8(ptr_add(out_p, 1), e)
        ptr_write_u8(ptr_add(out_p, 2), f)
        ptr_write_u8(ptr_add(out_p, 3), g)
        ptr_write_u8(ptr_add(out_p, 4), b)
        ptr_write_u8(ptr_add(out_p, 5), h)
        ptr_write_u8(ptr_add(out_p, 6), a)
        ptr_write_u8(ptr_add(out_p, 7), e)
        ptr_write_u8(ptr_add(out_p, 8), c)
        ptr_write_u8(ptr_add(out_p, 9), i)
        ptr_write_u8(ptr_add(out_p, 10), b)
        ptr_write_u8(ptr_add(out_p, 11), h)
        ptr_write_u8(ptr_add(out_p, 12), d)
        ptr_write_u8(ptr_add(out_p, 13), j)
        ptr_write_u8(ptr_add(out_p, 14), c)
        ptr_write_u8(ptr_add(out_p, 15), i)
    else:
        // B_HU_PRED
        a := vp8e_avg2(l0, l1)
        b := vp8e_avg2(l1, l2)
        c := vp8e_avg2(l2, l3)
        d := vp8e_avg3(l0, l1, l2)
        e := vp8e_avg3(l1, l2, l3)
        f := vp8e_avg3(l2, l3, l3)
        ptr_write_u8(ptr_add(out_p, 0), a)
        ptr_write_u8(ptr_add(out_p, 1), d)
        ptr_write_u8(ptr_add(out_p, 2), b)
        ptr_write_u8(ptr_add(out_p, 3), e)
        ptr_write_u8(ptr_add(out_p, 4), b)
        ptr_write_u8(ptr_add(out_p, 5), e)
        ptr_write_u8(ptr_add(out_p, 6), c)
        ptr_write_u8(ptr_add(out_p, 7), f)
        ptr_write_u8(ptr_add(out_p, 8), c)
        ptr_write_u8(ptr_add(out_p, 9), f)
        ptr_write_u8(ptr_add(out_p, 10), l3)
        ptr_write_u8(ptr_add(out_p, 11), l3)
        ptr_write_u8(ptr_add(out_p, 12), l3)
        ptr_write_u8(ptr_add(out_p, 13), l3)
        ptr_write_u8(ptr_add(out_p, 14), l3)
        ptr_write_u8(ptr_add(out_p, 15), l3)

fn vp8e_put_bmode(&e: Vp8BoolEnc, bm: int, p_off: int, &bprobs: vector[int]):
    if bm == 0:
        vp8e_put(e, 0, bprobs[(p_off + 0)])
        return
    vp8e_put(e, 1, bprobs[(p_off + 0)])
    if bm == 1:
        vp8e_put(e, 0, bprobs[(p_off + 1)])
        return
    vp8e_put(e, 1, bprobs[(p_off + 1)])
    if bm == 2:
        vp8e_put(e, 0, bprobs[(p_off + 2)])
        return
    vp8e_put(e, 1, bprobs[(p_off + 2)])
    if bm >= 3 and bm <= 5:
        vp8e_put(e, 0, bprobs[(p_off + 3)])
        if bm == 3:
            vp8e_put(e, 0, bprobs[(p_off + 4)])
        else:
            vp8e_put(e, 1, bprobs[(p_off + 4)])
            if bm == 4:
                vp8e_put(e, 0, bprobs[(p_off + 5)])
            else:
                vp8e_put(e, 1, bprobs[(p_off + 5)])
        return
    vp8e_put(e, 1, bprobs[(p_off + 3)])
    if bm == 6 or bm == 7:
        vp8e_put(e, 0, bprobs[(p_off + 6)])
        if bm == 6:
            vp8e_put(e, 0, bprobs[(p_off + 7)])
        else:
            vp8e_put(e, 1, bprobs[(p_off + 7)])
        return
    vp8e_put(e, 1, bprobs[(p_off + 6)])
    if bm == 8:
        vp8e_put(e, 0, bprobs[(p_off + 8)])
    else:
        vp8e_put(e, 1, bprobs[(p_off + 8)])

fn vp8e_bmode_cost(bm: int, p_off: int, &bprobs: vector[int], &cost0: vector[int]) -> int:
    c := 0
    if bm == 0:
        return cost0[(bprobs[(p_off + 0)])]
    c = c + cost0[(256 - bprobs[(p_off + 0)])]
    if bm == 1:
        return c + cost0[(bprobs[(p_off + 1)])]
    c = c + cost0[(256 - bprobs[(p_off + 1)])]
    if bm == 2:
        return c + cost0[(bprobs[(p_off + 2)])]
    c = c + cost0[(256 - bprobs[(p_off + 2)])]
    if bm >= 3 and bm <= 5:
        c = c + cost0[(bprobs[(p_off + 3)])]
        if bm == 3:
            return c + cost0[(bprobs[(p_off + 4)])]
        c = c + cost0[(256 - bprobs[(p_off + 4)])]
        if bm == 4:
            return c + cost0[(bprobs[(p_off + 5)])]
        return c + cost0[(256 - bprobs[(p_off + 5)])]
    c = c + cost0[(256 - bprobs[(p_off + 3)])]
    if bm == 6 or bm == 7:
        c = c + cost0[(bprobs[(p_off + 6)])]
        if bm == 6:
            return c + cost0[(bprobs[(p_off + 7)])]
        return c + cost0[(256 - bprobs[(p_off + 7)])]
    c = c + cost0[(256 - bprobs[(p_off + 6)])]
    if bm == 8:
        return c + cost0[(bprobs[(p_off + 8)])]
    return c + cost0[(256 - bprobs[(p_off + 8)])]

fn vp8e_tok_cost(av: int, p_off: int, &cprobs: vector[int], &cost0: vector[int], skip_eob: int) -> int:
    c := 0
    if av == 0:
        return cost0[(cprobs[(p_off + 0)])]
    if skip_eob == 0:
        c = c + cost0[(256 - cprobs[(p_off + 0)])]
    if av == 1:
        // tok 2 (val=1)
        return c + cost0[(256 - cprobs[(p_off + 1)])] + cost0[(cprobs[(p_off + 2)])] + 256
    c = c + cost0[(256 - cprobs[(p_off + 1)])] + cost0[(256 - cprobs[(p_off + 2)])]
    if av <= 4:
        c = c + cost0[(cprobs[(p_off + 3)])]
        if av == 2:
            return c + cost0[(cprobs[(p_off + 4)])] + 256
        c = c + cost0[(256 - cprobs[(p_off + 4)])]
        if av == 3:
            return c + cost0[(cprobs[(p_off + 5)])] + 256
        return c + cost0[(256 - cprobs[(p_off + 5)])] + 256
    c = c + cost0[(256 - cprobs[(p_off + 3)])]
    if av <= 10:
        c = c + cost0[(cprobs[(p_off + 6)])]
        if av <= 6:
            return c + cost0[(cprobs[(p_off + 7)])] + 512
        return c + cost0[(256 - cprobs[(p_off + 7)])] + 768
    c = c + cost0[(256 - cprobs[(p_off + 6)])]
    if av <= 34:
        c = c + cost0[(cprobs[(p_off + 8)])]
        if av <= 18:
            return c + cost0[(cprobs[(p_off + 9)])] + 1024
        return c + cost0[(256 - cprobs[(p_off + 9)])] + 1280
    c = c + cost0[(256 - cprobs[(p_off + 8)])]
    if av <= 66:
        return c + cost0[(cprobs[(p_off + 10)])] + 1536
    return c + cost0[(256 - cprobs[(p_off + 10)])] + 3072

fn vp8e_rdoq_block(dct_blk: ptr, q_dc: int, q_ac: int, ptype: int, first_c: int, init_ctx: int, &cprobs: vector[int], &cost0: vector[int], lam: int, out_q: ptr, out_dq: ptr, dp_cost: ptr, dp_lvl: ptr, dp_nxt: ptr) -> int:
    // Fast scan from 15 down to first_c to find last potentially nonzero coefficient
    last_nz := -1
    half_ac := q_ac >> 1
    ci := 15
    while ci >= first_c:
        zi := vp8_zz(ci)
        cv := ptr_read(ptr_add(dct_blk, zi * 8))
        acv := cv
        if acv < 0: acv = -acv
        q := q_ac
        hq := half_ac
        if ci == 0:
            q = q_dc
            hq = q_dc >> 1
        if acv + hq >= q:
            last_nz = ci
            break
        ci = ci - 1
    if last_nz < 0:
        ci = first_c
        while ci < 16:
            zi := vp8_zz(ci)
            ptr_write(ptr_add(out_q, zi * 8), 0)
            ptr_write(ptr_add(out_dq, zi * 8), 0)
            ci = ci + 1
        return 0
    // Backward DP from last_nz down to first_c with register-held dp0, dp1, dp2
    dp0 := 0
    dp1 := 0
    dp2 := 0
    tail_d := 0
    ci = last_nz + 1
    while ci < 16:
        zi := vp8_zz(ci)
        cv := ptr_read(ptr_add(dct_blk, zi * 8))
        tail_d = tail_d + cv * cv
        ptr_write(ptr_add(out_q, zi * 8), 0)
        ptr_write(ptr_add(out_dq, zi * 8), 0)
        ci = ci + 1
    ci = last_nz
    while ci >= first_c:
        zi := vp8_zz(ci)
        cv := ptr_read(ptr_add(dct_blk, zi * 8))
        acv := cv
        if acv < 0: acv = -acv
        q := q_ac
        hq := half_ac
        if ci == 0:
            q = q_dc
            hq = q_dc >> 1
        tail_d = tail_d + acv * acv
        lvl := (acv + hq) / q
        if lvl > 2047: lvl = 2047
        p_base := (ptype * 8 + vp8_band(ci)) * 3
        ndp0 := 0
        ndp1 := 0
        ndp2 := 0
        s := 0
        while s < 3:
            p_off := (p_base + s) * 11
            best_c := 9223372036854775800
            best_l := 0
            best_ns := 0
            if s != 0 or ci == first_c:
                eob_bits := cost0[(cprobs[(p_off + 0)])]
                best_c = (tail_d << 8) + lam * eob_bits
                best_l = -1
                best_ns = 0
            if ci < last_nz:
                sk_eob := 0
                if s == 0: sk_eob = 1
                z_bits := cost0[(cprobs[(p_off + 1)])]
                if sk_eob == 0:
                    z_bits = z_bits + cost0[(256 - cprobs[(p_off + 0)])]
                zc := ((acv * acv) << 8) + lam * z_bits + dp0
                if zc < best_c:
                    best_c = zc
                    best_l = 0
                    best_ns = 0
            if lvl > 0:
                sk_eob2 := 0
                if s == 0: sk_eob2 = 1
                err := acv - lvl * q
                ns := 1
                if lvl > 1: ns = 2
                fut := dp1
                if ns == 2: fut = dp2
                rbits := vp8e_tok_cost(lvl, p_off, cprobs, cost0, sk_eob2)
                cc := ((err * err) << 8) + lam * rbits + fut
                if cc < best_c:
                    best_c = cc
                    best_l = lvl
                    best_ns = ns
                if lvl > 1 and lvl <= 4:
                    cand := lvl - 1
                    err2 := acv - cand * q
                    ns2 := 1
                    if cand > 1: ns2 = 2
                    fut2 := dp1
                    if ns2 == 2: fut2 = dp2
                    rbits2 := vp8e_tok_cost(cand, p_off, cprobs, cost0, sk_eob2)
                    cc2 := ((err2 * err2) << 8) + lam * rbits2 + fut2
                    if cc2 < best_c:
                        best_c = cc2
                        best_l = cand
                        best_ns = ns2
            if s == 0: ndp0 = best_c
            elif s == 1: ndp1 = best_c
            else: ndp2 = best_c
            ptr_write(ptr_add(dp_lvl, (ci * 3 + s) * 8), best_l)
            ptr_write(ptr_add(dp_nxt, (ci * 3 + s) * 8), best_ns)
            s = s + 1
        dp0 = ndp0
        dp1 = ndp1
        dp2 = ndp2
        ci = ci - 1
    // Reconstruct optimal levels from ci = first_c, s = init_ctx
    has_nz := 0
    s := init_ctx
    if s > 2: s = 2
    ci = first_c
    eob_hit := 0
    while ci <= last_nz:
        zi := vp8_zz(ci)
        if eob_hit == 1:
            ptr_write(ptr_add(out_q, zi * 8), 0)
            ptr_write(ptr_add(out_dq, zi * 8), 0)
        else:
            bl := ptr_read(ptr_add(dp_lvl, (ci * 3 + s) * 8))
            if bl < 0:
                eob_hit = 1
                ptr_write(ptr_add(out_q, zi * 8), 0)
                ptr_write(ptr_add(out_dq, zi * 8), 0)
            else:
                q := q_ac
                if ci == 0: q = q_dc
                cv := ptr_read(ptr_add(dct_blk, zi * 8))
                qv := bl
                if cv < 0: qv = -bl
                ptr_write(ptr_add(out_q, zi * 8), qv)
                ptr_write(ptr_add(out_dq, zi * 8), qv * q)
                if qv != 0:
                    has_nz = 1
                s = ptr_read(ptr_add(dp_nxt, (ci * 3 + s) * 8))
        ci = ci + 1
    return has_nz

fn vp8e_quant_val(c: int, q: int, dz: int) -> int:
    neg := 0
    v := c
    if v < 0:
        neg = 1
        v = -v
    qv := (v + dz) / q
    if qv > 2047:
        qv = 2047
    if neg == 1:
        return -qv
    return qv

fn vp8e_put_token(&e: Vp8BoolEnc, tok: int, p_off: int, &cprobs: vector[int], skip_eob: int):
    // RFC 6386 Section 13.2 coeff_tree: 0=EOB, 1=0, 2=1, 3=2, 4=3, 5=4, 6..11=cat1..6
    if tok == 0:
        vp8e_put(e, 0, cprobs[(p_off + 0)])
        return
    if skip_eob == 0:
        vp8e_put(e, 1, cprobs[(p_off + 0)])
    if tok == 1:
        vp8e_put(e, 0, cprobs[(p_off + 1)])
        return
    vp8e_put(e, 1, cprobs[(p_off + 1)])
    if tok == 2:
        vp8e_put(e, 0, cprobs[(p_off + 2)])
        return
    vp8e_put(e, 1, cprobs[(p_off + 2)])
    if tok >= 3 and tok <= 5:
        vp8e_put(e, 0, cprobs[(p_off + 3)])
        if tok == 3:
            vp8e_put(e, 0, cprobs[(p_off + 4)])
        else:
            vp8e_put(e, 1, cprobs[(p_off + 4)])
            if tok == 4:
                vp8e_put(e, 0, cprobs[(p_off + 5)])
            else:
                vp8e_put(e, 1, cprobs[(p_off + 5)])
        return
    vp8e_put(e, 1, cprobs[(p_off + 3)])
    if tok == 6 or tok == 7:
        vp8e_put(e, 0, cprobs[(p_off + 6)])
        if tok == 6:
            vp8e_put(e, 0, cprobs[(p_off + 7)])
        else:
            vp8e_put(e, 1, cprobs[(p_off + 7)])
        return
    vp8e_put(e, 1, cprobs[(p_off + 6)])
    if tok == 8 or tok == 9:
        vp8e_put(e, 0, cprobs[(p_off + 8)])
        if tok == 8:
            vp8e_put(e, 0, cprobs[(p_off + 9)])
        else:
            vp8e_put(e, 1, cprobs[(p_off + 9)])
        return
    vp8e_put(e, 1, cprobs[(p_off + 8)])
    if tok == 10:
        vp8e_put(e, 0, cprobs[(p_off + 10)])
    else:
        vp8e_put(e, 1, cprobs[(p_off + 10)])

fn vp8e_encode_coefs(&e: Vp8BoolEnc, qblk: ptr, ptype: int, first_c: int, ctx: int, &cprobs: vector[int]) -> int:
    last_nz := -1
    ci := 15
    while ci >= first_c:
        zi := vp8_zz(ci)
        if ptr_read(ptr_add(qblk, zi * 8)) != 0:
            last_nz = ci
            break
        ci = ci - 1
    if last_nz < 0:
        p0 := ((ptype * 8 + vp8_band(first_c)) * 3 + ctx) * 11
        vp8e_put_token(e, 0, p0, cprobs, 0)
        return 0
    cat1_p := [159]
    cat2_p := [165, 145]
    cat3_p := [173, 148, 140]
    cat4_p := [176, 155, 140, 135]
    cat5_p := [180, 157, 141, 134, 130]
    cat6_p := [254, 254, 243, 230, 196, 177, 153, 140, 133, 130, 129]
    c_ctx := ctx
    skip_eob := 0
    ci = first_c
    while ci <= last_nz:
        zi := vp8_zz(ci)
        v := ptr_read(ptr_add(qblk, zi * 8))
        p_off := ((ptype * 8 + vp8_band(ci)) * 3 + c_ctx) * 11
        if v == 0:
            vp8e_put_token(e, 1, p_off, cprobs, skip_eob)
            c_ctx = 0
            skip_eob = 1
        else:
            sign := 0
            av := v
            if av < 0:
                sign = 1
                av = -av
            if av <= 4:
                vp8e_put_token(e, av + 1, p_off, cprobs, skip_eob)
            elif av <= 6:
                vp8e_put_token(e, 6, p_off, cprobs, skip_eob)
                vp8e_put(e, av - 5, cat1_p[(0)])
            elif av <= 10:
                vp8e_put_token(e, 7, p_off, cprobs, skip_eob)
                ev := av - 7
                vp8e_put(e, (ev >> 1) & 1, cat2_p[(0)])
                vp8e_put(e, ev & 1, cat2_p[(1)])
            elif av <= 18:
                vp8e_put_token(e, 8, p_off, cprobs, skip_eob)
                ev := av - 11
                vp8e_put(e, (ev >> 2) & 1, cat3_p[(0)])
                vp8e_put(e, (ev >> 1) & 1, cat3_p[(1)])
                vp8e_put(e, ev & 1, cat3_p[(2)])
            elif av <= 34:
                vp8e_put_token(e, 9, p_off, cprobs, skip_eob)
                ev := av - 19
                vp8e_put(e, (ev >> 3) & 1, cat4_p[(0)])
                vp8e_put(e, (ev >> 2) & 1, cat4_p[(1)])
                vp8e_put(e, (ev >> 1) & 1, cat4_p[(2)])
                vp8e_put(e, ev & 1, cat4_p[(3)])
            elif av <= 66:
                vp8e_put_token(e, 10, p_off, cprobs, skip_eob)
                ev := av - 35
                vp8e_put(e, (ev >> 4) & 1, cat5_p[(0)])
                vp8e_put(e, (ev >> 3) & 1, cat5_p[(1)])
                vp8e_put(e, (ev >> 2) & 1, cat5_p[(2)])
                vp8e_put(e, (ev >> 1) & 1, cat5_p[(3)])
                vp8e_put(e, ev & 1, cat5_p[(4)])
            else:
                vp8e_put_token(e, 11, p_off, cprobs, skip_eob)
                ev := av - 67
                k6 := 10
                while k6 >= 0:
                    vp8e_put(e, (ev >> k6) & 1, cat6_p[(10 - k6)])
                    k6 = k6 - 1
            vp8e_put(e, sign, 128)
            skip_eob = 0
            c_ctx = 1
            if av > 1:
                c_ctx = 2
        ci = ci + 1
    if last_nz < 15:
        p_eob := ((ptype * 8 + vp8_band(last_nz + 1)) * 3 + c_ctx) * 11
        vp8e_put_token(e, 0, p_eob, cprobs, 0)
    return 1

fn vp8e_cnt_bit(bit: int, idx: int, cnt0: ptr, cnt1: ptr):
    if bit == 0:
        ptr_write(ptr_add(cnt0, idx * 8), ptr_read(ptr_add(cnt0, idx * 8)) + 1)
    else:
        ptr_write(ptr_add(cnt1, idx * 8), ptr_read(ptr_add(cnt1, idx * 8)) + 1)

fn vp8e_count_token(tok: int, p_off: int, skip_eob: int, cnt0: ptr, cnt1: ptr):
    if tok == 0:
        vp8e_cnt_bit(0, p_off + 0, cnt0, cnt1)
        return
    if skip_eob == 0:
        vp8e_cnt_bit(1, p_off + 0, cnt0, cnt1)
    if tok == 1:
        vp8e_cnt_bit(0, p_off + 1, cnt0, cnt1)
        return
    vp8e_cnt_bit(1, p_off + 1, cnt0, cnt1)
    if tok == 2:
        vp8e_cnt_bit(0, p_off + 2, cnt0, cnt1)
        return
    vp8e_cnt_bit(1, p_off + 2, cnt0, cnt1)
    if tok >= 3 and tok <= 5:
        vp8e_cnt_bit(0, p_off + 3, cnt0, cnt1)
        if tok == 3:
            vp8e_cnt_bit(0, p_off + 4, cnt0, cnt1)
        else:
            vp8e_cnt_bit(1, p_off + 4, cnt0, cnt1)
            if tok == 4:
                vp8e_cnt_bit(0, p_off + 5, cnt0, cnt1)
            else:
                vp8e_cnt_bit(1, p_off + 5, cnt0, cnt1)
        return
    vp8e_cnt_bit(1, p_off + 3, cnt0, cnt1)
    if tok == 6 or tok == 7:
        vp8e_cnt_bit(0, p_off + 6, cnt0, cnt1)
        if tok == 6:
            vp8e_cnt_bit(0, p_off + 7, cnt0, cnt1)
        else:
            vp8e_cnt_bit(1, p_off + 7, cnt0, cnt1)
        return
    vp8e_cnt_bit(1, p_off + 6, cnt0, cnt1)
    if tok == 8 or tok == 9:
        vp8e_cnt_bit(0, p_off + 8, cnt0, cnt1)
        if tok == 8:
            vp8e_cnt_bit(0, p_off + 9, cnt0, cnt1)
        else:
            vp8e_cnt_bit(1, p_off + 9, cnt0, cnt1)
        return
    vp8e_cnt_bit(1, p_off + 8, cnt0, cnt1)
    if tok == 10:
        vp8e_cnt_bit(0, p_off + 10, cnt0, cnt1)
    else:
        vp8e_cnt_bit(1, p_off + 10, cnt0, cnt1)

fn vp8e_count_coefs(qblk: ptr, ptype: int, first_c: int, ctx: int, cnt0: ptr, cnt1: ptr) -> int:
    last_nz := -1
    ci := 15
    while ci >= first_c:
        zi := vp8_zz(ci)
        if ptr_read(ptr_add(qblk, zi * 8)) != 0:
            last_nz = ci
            break
        ci = ci - 1
    if last_nz < 0:
        p0 := ((ptype * 8 + vp8_band(first_c)) * 3 + ctx) * 11
        vp8e_count_token(0, p0, 0, cnt0, cnt1)
        return 0
    c_ctx := ctx
    skip_eob := 0
    ci = first_c
    while ci <= last_nz:
        zi := vp8_zz(ci)
        v := ptr_read(ptr_add(qblk, zi * 8))
        p_off := ((ptype * 8 + vp8_band(ci)) * 3 + c_ctx) * 11
        if v == 0:
            vp8e_count_token(1, p_off, skip_eob, cnt0, cnt1)
            c_ctx = 0
            skip_eob = 1
        else:
            av := v
            if av < 0:
                av = -av
            tok := 11
            if av <= 4:
                tok = av + 1
            elif av <= 6:
                tok = 6
            elif av <= 10:
                tok = 7
            elif av <= 18:
                tok = 8
            elif av <= 34:
                tok = 9
            elif av <= 66:
                tok = 10
            vp8e_count_token(tok, p_off, skip_eob, cnt0, cnt1)
            skip_eob = 0
            c_ctx = 1
            if av > 1:
                c_ctx = 2
        ci = ci + 1
    if last_nz < 15:
        p_eob := ((ptype * 8 + vp8_band(last_nz + 1)) * 3 + c_ctx) * 11
        vp8e_count_token(0, p_eob, 0, cnt0, cnt1)
    return 1

fn enc_write_webp_vp8(img: RawImage, out_path: string, quality: int, method: int) -> int:
    w := img.width
    h := img.height
    mb_w := (w + 15) / 16
    mb_h := (h + 15) / 16
    yw := mb_w * 16
    yh := mb_h * 16
    uvw := mb_w * 8
    uvh := mb_h * 8
    y_src := mem_alloc(yw * yh)
    u_src := mem_alloc(uvw * uvh)
    v_src := mem_alloc(uvw * uvh)
    y_rec := mem_alloc(yw * yh)
    u_rec := mem_alloc(uvw * uvh)
    v_rec := mem_alloc(uvw * uvh)

    // Convert RGBA -> YUV 4:2:0 (hoisted row pointers)
    y := 0
    while y < yh:
        sy := y
        if sy >= h: sy = h - 1
        src_row := ptr_add(img.rgba, sy * w * 4)
        dst_y_row := ptr_add(y_src, y * yw)
        x := 0
        while x < w:
            o := x * 4
            r := ptr_read_u8(ptr_add(src_row, o))
            g := ptr_read_u8(ptr_add(src_row, o + 1))
            b := ptr_read_u8(ptr_add(src_row, o + 2))
            yv := ((66 * r + 129 * g + 25 * b + 128) >> 8) + 16
            ptr_write_u8(ptr_add(dst_y_row, x), img_clamp8(yv))
            x = x + 1
        if w < yw:
            last_y := ptr_read_u8(ptr_add(dst_y_row, w - 1))
            while x < yw:
                ptr_write_u8(ptr_add(dst_y_row, x), last_y)
                x = x + 1
        y = y + 1
    cy := 0
    while cy < uvh:
        sy0 := cy * 2
        sy1 := sy0 + 1
        if sy0 >= h: sy0 = h - 1
        if sy1 >= h: sy1 = h - 1
        r0_p := ptr_add(img.rgba, sy0 * w * 4)
        r1_p := ptr_add(img.rgba, sy1 * w * 4)
        du_p := ptr_add(u_src, cy * uvw)
        dv_p := ptr_add(v_src, cy * uvw)
        cx := 0
        while cx < uvw:
            sx0 := cx * 2
            sx1 := sx0 + 1
            if sx0 >= w: sx0 = w - 1
            if sx1 >= w: sx1 = w - 1
            o0 := sx0 * 4
            o1 := sx1 * 4
            r := (ptr_read_u8(ptr_add(r0_p, o0)) + ptr_read_u8(ptr_add(r0_p, o1)) + ptr_read_u8(ptr_add(r1_p, o0)) + ptr_read_u8(ptr_add(r1_p, o1)) + 2) >> 2
            g := (ptr_read_u8(ptr_add(r0_p, o0 + 1)) + ptr_read_u8(ptr_add(r0_p, o1 + 1)) + ptr_read_u8(ptr_add(r1_p, o0 + 1)) + ptr_read_u8(ptr_add(r1_p, o1 + 1)) + 2) >> 2
            b := (ptr_read_u8(ptr_add(r0_p, o0 + 2)) + ptr_read_u8(ptr_add(r0_p, o1 + 2)) + ptr_read_u8(ptr_add(r1_p, o0 + 2)) + ptr_read_u8(ptr_add(r1_p, o1 + 2)) + 2) >> 2
            uv := ((-38 * r - 74 * g + 112 * b + 128) >> 8) + 128
            vv := ((112 * r - 94 * g - 18 * b + 128) >> 8) + 128
            ptr_write_u8(ptr_add(du_p, cx), img_clamp8(uv))
            ptr_write_u8(ptr_add(dv_p, cx), img_clamp8(vv))
            cx = cx + 1
        cy = cy + 1

    // Map quality 0..100 -> VP8 quant index (matched to libwebp perceptual curve)
    qi := 0
    if quality >= 80:
        qi = (100 - quality) * 23 / 20
    elif quality >= 50:
        qi = 23 + (80 - quality) * 41 / 30
    else:
        qi = 127 - quality * 63 / 50
    if qi < 0: qi = 0
    if qi > 127: qi = 127
    dc_q := vp8_dc_q(qi)
    ac_q := vp8_ac_q(qi)
    y2_dc_q := dc_q * 2
    y2_ac_q := ac_q * 155 / 100
    if y2_ac_q < 8: y2_ac_q = 8

    cprobs := vp8_default_coef_probs()
    uprobs := vp8_coef_update_probs()

    e1 := vp8e_new(yw * yh)
    // Per-MB mode + skip arrays for P0
    nmb := mb_w * mb_h
    mb_ym := mem_alloc(nmb * 8)
    mb_uvm := mem_alloc(nmb * 8)
    mb_sk := mem_alloc(nmb * 8)
    skip_cnt := 0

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

    res_blk := mem_alloc(16 * 8)
    dct_blk := mem_alloc(16 * 8)
    q_blk := mem_alloc(16 * 8)
    dq_blk := mem_alloc(16 * 8)
    y2_in := mem_alloc(16 * 8)
    y2_wht := mem_alloc(16 * 8)
    y2_q := mem_alloc(16 * 8)
    y2_dq := mem_alloc(16 * 8)
    y2_iwht := mem_alloc(16 * 8)
    tmp_p := mem_alloc(256)
    best_p := mem_alloc(256)
    all_q := mem_alloc(25 * 16 * 8)
    all_dq := mem_alloc(25 * 16 * 8)
    dp_cost := mem_alloc(17 * 3 * 8)
    dp_lvl := mem_alloc(17 * 3 * 8)
    dp_nxt := mem_alloc(17 * 3 * 8)
    use_rdoq := 0
    if method >= 4:
        use_rdoq = 1
    rdoq_lam := (ac_q * ac_q) >> 3
    if rdoq_lam < 2: rdoq_lam = 2
    two_pass := 0
    if method >= 2:
        two_pass = 1
    use_bpred := 0
    bprobs := vp8_kf_bmode_probs()
    cost0 := vp8_cost0_table()
    mb_q_all := null
    cnt0 := null
    cnt1 := null
    upd_flags := null
    mb_bm := null
    top_bm := null
    b_rec_tmp := null
    all_q16 := null
    all_dq16 := null
    if two_pass == 1:
        mb_q_all = mem_alloc(nmb * 25 * 16 * 8)
        cnt0 = mem_alloc(1056 * 8)
        cnt1 = mem_alloc(1056 * 8)
        upd_flags = mem_alloc(1056 * 8)
        ui0 := 0
        while ui0 < 1056:
            ptr_write(ptr_add(cnt0, ui0 * 8), 0)
            ptr_write(ptr_add(cnt1, ui0 * 8), 0)
            ptr_write(ptr_add(upd_flags, ui0 * 8), 0)
            ui0 = ui0 + 1
    if use_bpred == 1:
        mb_bm = mem_alloc(nmb * 16 * 8)
        top_bm = mem_alloc(mb_w * 4 * 8)
        b_rec_tmp = mem_alloc(256)
        all_q16 = mem_alloc(16 * 16 * 8)
        all_dq16 = mem_alloc(16 * 16 * 8)
        bi0 := 0
        while bi0 < mb_w * 4:
            ptr_write(ptr_add(top_bm, bi0 * 8), 0)
            bi0 = bi0 + 1

    mby := 0
    while mby < mb_h:
        left_y := [0, 0, 0, 0]
        left_u := [0, 0]
        left_v := [0, 0]
        left_y2 := 0
        left_bm := [0, 0, 0, 0]
        mbx := 0
        while mbx < mb_w:
            ym := 0
            uvm := 0
            if method >= 2:
                ym = vp8e_best_mode(y_src, y_rec, yw, mbx * 16, mby * 16, 16, tmp_p, best_p)
            else:
                vp8e_pred_block(y_rec, yw, mbx * 16, mby * 16, ym, 16, best_p)
            // Copy prediction to y_rec
            py := 0
            while py < 16:
                y_row := (mby * 16 + py) * yw + mbx * 16
                p_row := py * 16
                px := 0
                while px < 16:
                    ptr_write_u8(ptr_add(y_rec, y_row + px), ptr_read_u8(ptr_add(best_p, p_row + px)))
                    px = px + 1
                py = py + 1
            if method >= 2:
                uvm = vp8e_best_mode(u_src, u_rec, uvw, mbx * 8, mby * 8, 8, tmp_p, best_p)
            else:
                vp8e_pred_block(u_rec, uvw, mbx * 8, mby * 8, uvm, 8, best_p)
            py = 0
            while py < 8:
                u_row := (mby * 8 + py) * uvw + mbx * 8
                p_row := py * 8
                px := 0
                while px < 8:
                    ptr_write_u8(ptr_add(u_rec, u_row + px), ptr_read_u8(ptr_add(best_p, p_row + px)))
                    px = px + 1
                py = py + 1
            vp8e_pred_block(v_rec, uvw, mbx * 8, mby * 8, uvm, 8, best_p)
            py = 0
            while py < 8:
                v_row := (mby * 8 + py) * uvw + mbx * 8
                p_row := py * 8
                px := 0
                while px < 8:
                    ptr_write_u8(ptr_add(v_rec, v_row + px), ptr_read_u8(ptr_add(best_p, p_row + px)))
                    px = px + 1
                py = py + 1

            mb_has_nz := 0
            // 16 Y blocks -> FDCT + collect DC for Y2
            by := 0
            while by < 4:
                bx := 0
                while bx < 4:
                    bi := by * 4 + bx
                    ry := 0
                    while ry < 4:
                        rx := 0
                        while rx < 4:
                            off := (mby * 16 + by * 4 + ry) * yw + mbx * 16 + bx * 4 + rx
                            ptr_write(ptr_add(res_blk, (ry * 4 + rx) * 8), ptr_read_u8(ptr_add(y_src, off)) - ptr_read_u8(ptr_add(y_rec, off)))
                            rx = rx + 1
                        ry = ry + 1
                    vp8_fdct4x4(res_blk, 4, dct_blk)
                    ptr_write(ptr_add(y2_in, bi * 8), ptr_read(dct_blk))
                    ptr_write(ptr_add(all_q, (bi * 16) * 8), 0)
                    ptr_write(ptr_add(all_dq, (bi * 16) * 8), 0)
                    if use_rdoq == 1:
                        ctx_yq := left_y[(by)] + ptr_read(ptr_add(top_y, (mbx * 4 + bx) * 8))
                        if vp8e_rdoq_block(dct_blk, dc_q, ac_q, 0, 1, ctx_yq, cprobs, cost0, rdoq_lam, ptr_add(all_q, bi * 16 * 8), ptr_add(all_dq, bi * 16 * 8), dp_cost, dp_lvl, dp_nxt) != 0:
                            mb_has_nz = 1
                    else:
                        ci := 1
                        while ci < 16:
                            qv := vp8e_quant_val(ptr_read(ptr_add(dct_blk, ci * 8)), ac_q, ac_q / 3)
                            ptr_write(ptr_add(all_q, (bi * 16 + ci) * 8), qv)
                            ptr_write(ptr_add(all_dq, (bi * 16 + ci) * 8), qv * ac_q)
                            if qv != 0:
                                mb_has_nz = 1
                            ci = ci + 1
                    bx = bx + 1
                by = by + 1

            // Y2 WHT + quantize
            vp8_fwht4x4(y2_in, y2_wht)
            ci := 0
            while ci < 16:
                q_step := y2_ac_q
                if ci == 0: q_step = y2_dc_q
                qv := vp8e_quant_val(ptr_read(ptr_add(y2_wht, ci * 8)), q_step, q_step / 3)
                ptr_write(ptr_add(y2_q, ci * 8), qv)
                ptr_write(ptr_add(y2_dq, ci * 8), qv * q_step)
                if qv != 0:
                    mb_has_nz = 1
                ci = ci + 1
            vp8_iwht4x4(y2_dq, y2_iwht)

            mbi := mby * mb_w + mbx
            if use_bpred == 1:
                // Reconstruct I16 into b_rec_tmp and measure SSE + nz count
                py = 0
                while py < 16:
                    y_row := (mby * 16 + py) * yw + mbx * 16
                    p_row := py * 16
                    px := 0
                    while px < 16:
                        ptr_write_u8(ptr_add(b_rec_tmp, p_row + px), ptr_read_u8(ptr_add(y_rec, y_row + px)))
                        px = px + 1
                    py = py + 1
                nz16_cnt := 0
                by = 0
                while by < 4:
                    bx := 0
                    while bx < 4:
                        bi := by * 4 + bx
                        dc2 := ptr_read(ptr_add(y2_iwht, bi * 8))
                        ptr_write(ptr_add(all_dq, bi * 16 * 8), dc2)
                        bnz := 0
                        ci = 0
                        while ci < 16:
                            qv := ptr_read(ptr_add(all_q, (bi * 16 + ci) * 8))
                            ptr_write(ptr_add(all_q16, (bi * 16 + ci) * 8), qv)
                            ptr_write(ptr_add(all_dq16, (bi * 16 + ci) * 8), ptr_read(ptr_add(all_dq, (bi * 16 + ci) * 8)))
                            if qv != 0:
                                nz16_cnt = nz16_cnt + 1
                                bnz = 1
                            ci = ci + 1
                        if bnz != 0 or dc2 != 0:
                            vp8_idct4x4(ptr_add(all_dq, bi * 16 * 8), ptr_add(b_rec_tmp, by * 4 * 16 + bx * 4), 16)
                        bx = bx + 1
                    by = by + 1
                ci = 0
                while ci < 16:
                    if ptr_read(ptr_add(y2_q, ci * 8)) != 0:
                        nz16_cnt = nz16_cnt + 1
                    ci = ci + 1
                sse16 := 0
                py = 0
                while py < 16:
                    y_row := (mby * 16 + py) * yw + mbx * 16
                    p_row := py * 16
                    px := 0
                    while px < 16:
                        d := ptr_read_u8(ptr_add(y_src, y_row + px)) - ptr_read_u8(ptr_add(b_rec_tmp, p_row + px))
                        sse16 = sse16 + d * d
                        px = px + 1
                    py = py + 1

                // Try B_PRED (4x4 intra) directly into y_rec
                b_nz_cnt := 0
                b_has_nz := 0
                bmode_bits := 0
                cur_top_bm := [ptr_read(ptr_add(top_bm, (mbx * 4 + 0) * 8)), ptr_read(ptr_add(top_bm, (mbx * 4 + 1) * 8)), ptr_read(ptr_add(top_bm, (mbx * 4 + 2) * 8)), ptr_read(ptr_add(top_bm, (mbx * 4 + 3) * 8))]
                cur_left_bm := [left_bm[(0)], left_bm[(1)], left_bm[(2)], left_bm[(3)]]
                by = 0
                while by < 4:
                    bx := 0
                    while bx < 4:
                        bi := by * 4 + bx
                        sx0 := mbx * 16 + bx * 4
                        sy0 := mby * 16 + by * 4
                        ar_y := sy0 - 1
                        if by > 0 and bx == 3:
                            ar_y = mby * 16 - 1
                        p_off_bm := (cur_top_bm[(bx)] * 10 + cur_left_bm[(by)]) * 9
                        best_bm := 0
                        best_b_score := 2147483647
                        bm := 0
                        while bm < 2:
                            vp8e_pred4x4(y_rec, yw, sx0, sy0, ar_y, bm, tmp_p)
                            bsse := 0
                            ry := 0
                            while ry < 4:
                                s_off := (sy0 + ry) * yw + sx0
                                p_off := ry * 4
                                rx := 0
                                while rx < 4:
                                    d := ptr_read_u8(ptr_add(y_src, s_off + rx)) - ptr_read_u8(ptr_add(tmp_p, p_off + rx))
                                    bsse = bsse + d * d
                                    rx = rx + 1
                                ry = ry + 1
                            mcost := vp8e_bmode_cost(bm, p_off_bm, bprobs, cost0)
                            score := bsse + ((mcost * ac_q * ac_q) >> 11)
                            if score < best_b_score:
                                best_b_score = score
                                best_bm = bm
                                bi0 := 0
                                while bi0 < 16:
                                    ptr_write_u8(ptr_add(best_p, bi0), ptr_read_u8(ptr_add(tmp_p, bi0)))
                                    bi0 = bi0 + 1
                            bm = bm + 1
                        bmode_bits = bmode_bits + vp8e_bmode_cost(best_bm, p_off_bm, bprobs, cost0)
                        ptr_write(ptr_add(mb_bm, (mbi * 16 + bi) * 8), best_bm)
                        cur_top_bm[(bx)] = best_bm
                        cur_left_bm[(by)] = best_bm
                        // Copy best_p to y_rec and residual -> FDCT -> quantize -> IDCT
                        ry := 0
                        while ry < 4:
                            s_off := (sy0 + ry) * yw + sx0
                            p_off := ry * 4
                            rx := 0
                            while rx < 4:
                                pv := ptr_read_u8(ptr_add(best_p, p_off + rx))
                                ptr_write_u8(ptr_add(y_rec, s_off + rx), pv)
                                ptr_write(ptr_add(res_blk, (p_off + rx) * 8), ptr_read_u8(ptr_add(y_src, s_off + rx)) - pv)
                                rx = rx + 1
                            ry = ry + 1
                        vp8_fdct4x4(res_blk, 4, dct_blk)
                        bnz4 := 0
                        ci = 0
                        while ci < 16:
                            q_step := ac_q
                            if ci == 0: q_step = dc_q
                            qv := vp8e_quant_val(ptr_read(ptr_add(dct_blk, ci * 8)), q_step, q_step / 3)
                            ptr_write(ptr_add(all_q, (bi * 16 + ci) * 8), qv)
                            ptr_write(ptr_add(all_dq, (bi * 16 + ci) * 8), qv * q_step)
                            if qv != 0:
                                b_has_nz = 1
                                b_nz_cnt = b_nz_cnt + 1
                                bnz4 = 1
                            ci = ci + 1
                        if bnz4 != 0:
                            vp8_idct4x4(ptr_add(all_dq, bi * 16 * 8), ptr_add(y_rec, sy0 * yw + sx0), yw)
                        bx = bx + 1
                    by = by + 1
                sse4 := 0
                py = 0
                while py < 16:
                    y_row := (mby * 16 + py) * yw + mbx * 16
                    px := 0
                    while px < 16:
                        d := ptr_read_u8(ptr_add(y_src, y_row + px)) - ptr_read_u8(ptr_add(y_rec, y_row + px))
                        sse4 = sse4 + d * d
                        px = px + 1
                    py = py + 1
                lam_mb := (ac_q * ac_q) >> 4
                if lam_mb < 1: lam_mb = 1
                rd16 := sse16 + nz16_cnt * 6 * lam_mb
                rd4 := sse4 + (b_nz_cnt * 6 + (bmode_bits >> 8)) * lam_mb
                if rd4 < rd16:
                    ym = 4
                    mb_has_nz = b_has_nz
                    bi0 := 0
                    while bi0 < 4:
                        ptr_write(ptr_add(top_bm, (mbx * 4 + bi0) * 8), cur_top_bm[(bi0)])
                        left_bm[(bi0)] = cur_left_bm[(bi0)]
                        bi0 = bi0 + 1
                else:
                    // Restore I16 reconstruction and all_q16
                    py = 0
                    while py < 16:
                        y_row := (mby * 16 + py) * yw + mbx * 16
                        p_row := py * 16
                        px := 0
                        while px < 16:
                            ptr_write_u8(ptr_add(y_rec, y_row + px), ptr_read_u8(ptr_add(b_rec_tmp, p_row + px)))
                            px = px + 1
                        py = py + 1
                    bi0 := 0
                    while bi0 < 256:
                        ptr_write(ptr_add(all_q, bi0 * 8), ptr_read(ptr_add(all_q16, bi0 * 8)))
                        ptr_write(ptr_add(all_dq, bi0 * 8), ptr_read(ptr_add(all_dq16, bi0 * 8)))
                        bi0 = bi0 + 1
                    ym_bm := 0
                    if ym == 1: ym_bm = 2
                    elif ym == 2: ym_bm = 3
                    elif ym == 3: ym_bm = 1
                    bi0 = 0
                    while bi0 < 4:
                        ptr_write(ptr_add(top_bm, (mbx * 4 + bi0) * 8), ym_bm)
                        left_bm[(bi0)] = ym_bm
                        bi0 = bi0 + 1

            // 4 U + 4 V blocks
            pl := 0
            while pl < 2:
                spl := u_src
                rpl := u_rec
                if pl == 1:
                    spl = v_src
                    rpl = v_rec
                by = 0
                while by < 2:
                    bx := 0
                    while bx < 2:
                        bi := 16 + pl * 4 + by * 2 + bx
                        ry := 0
                        while ry < 4:
                            rx := 0
                            while rx < 4:
                                off := (mby * 8 + by * 4 + ry) * uvw + mbx * 8 + bx * 4 + rx
                                ptr_write(ptr_add(res_blk, (ry * 4 + rx) * 8), ptr_read_u8(ptr_add(spl, off)) - ptr_read_u8(ptr_add(rpl, off)))
                                rx = rx + 1
                            ry = ry + 1
                        vp8_fdct4x4(res_blk, 4, dct_blk)
                        ci = 0
                        while ci < 16:
                            q_step := ac_q
                            if ci == 0: q_step = dc_q
                            qv := vp8e_quant_val(ptr_read(ptr_add(dct_blk, ci * 8)), q_step, q_step / 3)
                            ptr_write(ptr_add(all_q, (bi * 16 + ci) * 8), qv)
                            ptr_write(ptr_add(all_dq, (bi * 16 + ci) * 8), qv * q_step)
                            if qv != 0:
                                mb_has_nz = 1
                            ci = ci + 1
                        bx = bx + 1
                    by = by + 1
                pl = pl + 1

            ptr_write(ptr_add(mb_ym, mbi * 8), ym)
            ptr_write(ptr_add(mb_uvm, mbi * 8), uvm)
            if mb_has_nz == 0:
                ptr_write(ptr_add(mb_sk, mbi * 8), 1)
                skip_cnt = skip_cnt + 1
                left_y2 = 0
                ptr_write(ptr_add(top_y2, mbx * 8), 0)
                zi = 0
                while zi < 4:
                    left_y[(zi)] = 0
                    ptr_write(ptr_add(top_y, (mbx * 4 + zi) * 8), 0)
                    zi = zi + 1
                zi = 0
                while zi < 2:
                    left_u[(zi)] = 0
                    left_v[(zi)] = 0
                    ptr_write(ptr_add(top_u, (mbx * 2 + zi) * 8), 0)
                    ptr_write(ptr_add(top_v, (mbx * 2 + zi) * 8), 0)
                    zi = zi + 1
            else:
                ptr_write(ptr_add(mb_sk, mbi * 8), 0)
                if two_pass == 1:
                    // Save y2_q + all_q into mb_q_all and count token frequencies
                    q_dst := ptr_add(mb_q_all, mbi * 400 * 8)
                    qi2 := 0
                    while qi2 < 16:
                        ptr_write(ptr_add(q_dst, qi2 * 8), ptr_read(ptr_add(y2_q, qi2 * 8)))
                        qi2 = qi2 + 1
                    qi2 = 0
                    while qi2 < 384:
                        ptr_write(ptr_add(q_dst, (16 + qi2) * 8), ptr_read(ptr_add(all_q, qi2 * 8)))
                        qi2 = qi2 + 1
                    if ym != 4:
                        nz2 := vp8e_count_coefs(y2_q, 1, 0, left_y2 + ptr_read(ptr_add(top_y2, mbx * 8)), cnt0, cnt1)
                        left_y2 = nz2
                        ptr_write(ptr_add(top_y2, mbx * 8), nz2)
                else:
                    if ym != 4:
                        nz2 := vp8e_encode_coefs(e1, y2_q, 1, 0, left_y2 + ptr_read(ptr_add(top_y2, mbx * 8)), cprobs)
                        left_y2 = nz2
                        ptr_write(ptr_add(top_y2, mbx * 8), nz2)
                by = 0
                while by < 4:
                    bx := 0
                    while bx < 4:
                        bi := by * 4 + bx
                        ctx_y := left_y[(by)] + ptr_read(ptr_add(top_y, (mbx * 4 + bx) * 8))
                        y_ptype := 0
                        y_fc := 1
                        if ym == 4:
                            y_ptype = 3
                            y_fc = 0
                        nzy := 0
                        if two_pass == 1:
                            nzy = vp8e_count_coefs(ptr_add(all_q, bi * 16 * 8), y_ptype, y_fc, ctx_y, cnt0, cnt1)
                        else:
                            nzy = vp8e_encode_coefs(e1, ptr_add(all_q, bi * 16 * 8), y_ptype, y_fc, ctx_y, cprobs)
                        left_y[(by)] = nzy
                        ptr_write(ptr_add(top_y, (mbx * 4 + bx) * 8), nzy)
                        if use_bpred == 0:
                            dc2 := ptr_read(ptr_add(y2_iwht, bi * 8))
                            ptr_write(ptr_add(all_dq, bi * 16 * 8), dc2)
                            if nzy != 0 or dc2 != 0:
                                vp8_idct4x4(ptr_add(all_dq, bi * 16 * 8), ptr_add(y_rec, (mby * 16 + by * 4) * yw + mbx * 16 + bx * 4), yw)
                        bx = bx + 1
                    by = by + 1
                by = 0
                while by < 2:
                    bx := 0
                    while bx < 2:
                        bi := 16 + by * 2 + bx
                        ctx_u := left_u[(by)] + ptr_read(ptr_add(top_u, (mbx * 2 + bx) * 8))
                        nzu := 0
                        if two_pass == 1:
                            nzu = vp8e_count_coefs(ptr_add(all_q, bi * 16 * 8), 2, 0, ctx_u, cnt0, cnt1)
                        else:
                            nzu = vp8e_encode_coefs(e1, ptr_add(all_q, bi * 16 * 8), 2, 0, ctx_u, cprobs)
                        left_u[(by)] = nzu
                        ptr_write(ptr_add(top_u, (mbx * 2 + bx) * 8), nzu)
                        if nzu != 0:
                            vp8_idct4x4(ptr_add(all_dq, bi * 16 * 8), ptr_add(u_rec, (mby * 8 + by * 4) * uvw + mbx * 8 + bx * 4), uvw)
                        bx = bx + 1
                    by = by + 1
                by = 0
                while by < 2:
                    bx := 0
                    while bx < 2:
                        bi := 20 + by * 2 + bx
                        ctx_v := left_v[(by)] + ptr_read(ptr_add(top_v, (mbx * 2 + bx) * 8))
                        nzv := 0
                        if two_pass == 1:
                            nzv = vp8e_count_coefs(ptr_add(all_q, bi * 16 * 8), 2, 0, ctx_v, cnt0, cnt1)
                        else:
                            nzv = vp8e_encode_coefs(e1, ptr_add(all_q, bi * 16 * 8), 2, 0, ctx_v, cprobs)
                        left_v[(by)] = nzv
                        ptr_write(ptr_add(top_v, (mbx * 2 + bx) * 8), nzv)
                        if nzv != 0:
                            vp8_idct4x4(ptr_add(all_dq, bi * 16 * 8), ptr_add(v_rec, (mby * 8 + by * 4) * uvw + mbx * 8 + bx * 4), uvw)
                        bx = bx + 1
                    by = by + 1
            mbx = mbx + 1
        mby = mby + 1

    if two_pass == 1:
        cost0 = vp8_cost0_table()
        ui1 := 0
        while ui1 < 1056:
            n0 := ptr_read(ptr_add(cnt0, ui1 * 8))
            n1 := ptr_read(ptr_add(cnt1, ui1 * 8))
            tot := n0 + n1
            if tot > 8:
                new_p := (n0 * 256 + (tot >> 1)) / tot
                if new_p < 1: new_p = 1
                if new_p > 255: new_p = 255
                old_p := cprobs[(ui1)]
                if new_p != old_p:
                    old_cost := n0 * cost0[(old_p)] + n1 * cost0[(256 - old_p)]
                    new_cost := n0 * cost0[(new_p)] + n1 * cost0[(256 - new_p)]
                    up := uprobs[(ui1)]
                    upd_cost := cost0[(256 - up)] - cost0[(up)] + 2048
                    if old_cost - new_cost > upd_cost:
                        cprobs[(ui1)] = new_p
                        ptr_write(ptr_add(upd_flags, ui1 * 8), 1)
            ui1 = ui1 + 1
        zi = 0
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
        mby = 0
        while mby < mb_h:
            left_y := [0, 0, 0, 0]
            left_u := [0, 0]
            left_v := [0, 0]
            left_y2 := 0
            mbx := 0
            while mbx < mb_w:
                mbi := mby * mb_w + mbx
                if ptr_read(ptr_add(mb_sk, mbi * 8)) == 1:
                    left_y2 = 0
                    ptr_write(ptr_add(top_y2, mbx * 8), 0)
                    zi = 0
                    while zi < 4:
                        left_y[(zi)] = 0
                        ptr_write(ptr_add(top_y, (mbx * 4 + zi) * 8), 0)
                        zi = zi + 1
                    zi = 0
                    while zi < 2:
                        left_u[(zi)] = 0
                        left_v[(zi)] = 0
                        ptr_write(ptr_add(top_u, (mbx * 2 + zi) * 8), 0)
                        ptr_write(ptr_add(top_v, (mbx * 2 + zi) * 8), 0)
                        zi = zi + 1
                else:
                    q_src := ptr_add(mb_q_all, mbi * 400 * 8)
                    ym2 := ptr_read(ptr_add(mb_ym, mbi * 8))
                    if ym2 != 4:
                        nz2 := vp8e_encode_coefs(e1, q_src, 1, 0, left_y2 + ptr_read(ptr_add(top_y2, mbx * 8)), cprobs)
                        left_y2 = nz2
                        ptr_write(ptr_add(top_y2, mbx * 8), nz2)
                    by := 0
                    while by < 4:
                        bx := 0
                        while bx < 4:
                            bi := by * 4 + bx
                            ctx_y := left_y[(by)] + ptr_read(ptr_add(top_y, (mbx * 4 + bx) * 8))
                            y_ptype := 0
                            y_fc := 1
                            if ym2 == 4:
                                y_ptype = 3
                                y_fc = 0
                            nzy := vp8e_encode_coefs(e1, ptr_add(q_src, (16 + bi * 16) * 8), y_ptype, y_fc, ctx_y, cprobs)
                            left_y[(by)] = nzy
                            ptr_write(ptr_add(top_y, (mbx * 4 + bx) * 8), nzy)
                            bx = bx + 1
                        by = by + 1
                    by = 0
                    while by < 2:
                        bx := 0
                        while bx < 2:
                            bi := 16 + by * 2 + bx
                            ctx_u := left_u[(by)] + ptr_read(ptr_add(top_u, (mbx * 2 + bx) * 8))
                            nzu := vp8e_encode_coefs(e1, ptr_add(q_src, (16 + bi * 16) * 8), 2, 0, ctx_u, cprobs)
                            left_u[(by)] = nzu
                            ptr_write(ptr_add(top_u, (mbx * 2 + bx) * 8), nzu)
                            bx = bx + 1
                        by = by + 1
                    by = 0
                    while by < 2:
                        bx := 0
                        while bx < 2:
                            bi := 20 + by * 2 + bx
                            ctx_v := left_v[(by)] + ptr_read(ptr_add(top_v, (mbx * 2 + bx) * 8))
                            nzv := vp8e_encode_coefs(e1, ptr_add(q_src, (16 + bi * 16) * 8), 2, 0, ctx_v, cprobs)
                            left_v[(by)] = nzv
                            ptr_write(ptr_add(top_v, (mbx * 2 + bx) * 8), nzv)
                            bx = bx + 1
                        by = by + 1
                mbx = mbx + 1
            mby = mby + 1
    vp8e_flush(e1)

    // Encode Partition 0
    lf_level := (qi * 3) / 8
    if lf_level > 63: lf_level = 63
    if qi == 0: lf_level = 0
    e0 := vp8e_new(nmb + 2048)
    vp8e_put(e0, 0, 128) // color_space
    vp8e_put(e0, 0, 128) // clamping
    vp8e_put(e0, 0, 128) // segmentation_enabled
    vp8e_put(e0, 0, 128) // filter_type
    vp8e_lit(e0, lf_level, 6) // loop_filter_level
    vp8e_lit(e0, 0, 3)   // sharpness
    vp8e_put(e0, 0, 128) // lf_adj_enabled
    vp8e_lit(e0, 0, 2)   // log2_nbr_of_dct_partitions = 0 (1 partition)
    vp8e_lit(e0, qi, 7)  // y_ac_qi
    vp8e_put(e0, 0, 128) // y_dc_delta
    vp8e_put(e0, 0, 128) // y2_dc_delta
    vp8e_put(e0, 0, 128) // y2_ac_delta
    vp8e_put(e0, 0, 128) // uv_dc_delta
    vp8e_put(e0, 0, 128) // uv_ac_delta
    vp8e_put(e0, 0, 128) // refresh_entropy_probs
    ui := 0
    while ui < 1056:
        uf := 0
        if two_pass == 1:
            uf = ptr_read(ptr_add(upd_flags, ui * 8))
        vp8e_put(e0, uf, uprobs[(ui)])
        if uf == 1:
            vp8e_lit(e0, cprobs[(ui)], 8)
        ui = ui + 1
    has_skip := 0
    if skip_cnt > 0:
        has_skip = 1
    prob_skip := 255
    if has_skip == 1 and nmb > 0:
        prob_skip = (nmb - skip_cnt) * 255 / nmb
        if prob_skip < 1: prob_skip = 1
        if prob_skip > 254: prob_skip = 254
    vp8e_put(e0, has_skip, 128) // mb_no_skip_coeff
    if has_skip == 1:
        vp8e_lit(e0, prob_skip, 8)
    ym_probs := [145, 156, 163, 128]
    uvm_probs := [142, 114, 183]
    if use_bpred == 1:
        bi0 := 0
        while bi0 < mb_w * 4:
            ptr_write(ptr_add(top_bm, bi0 * 8), 0)
            bi0 = bi0 + 1
    mby_p0 := 0
    while mby_p0 < mb_h:
        left_bm_p0 := [0, 0, 0, 0]
        mbx_p0 := 0
        while mbx_p0 < mb_w:
            mbi := mby_p0 * mb_w + mbx_p0
            if has_skip == 1:
                vp8e_put(e0, ptr_read(ptr_add(mb_sk, mbi * 8)), prob_skip)
            ym := ptr_read(ptr_add(mb_ym, mbi * 8))
            if ym == 4:
                vp8e_put(e0, 0, ym_probs[(0)])
                by := 0
                while by < 4:
                    bx := 0
                    while bx < 4:
                        bi := by * 4 + bx
                        bm := ptr_read(ptr_add(mb_bm, (mbi * 16 + bi) * 8))
                        p_off_bm := (ptr_read(ptr_add(top_bm, (mbx_p0 * 4 + bx) * 8)) * 10 + left_bm_p0[(by)]) * 9
                        vp8e_put_bmode(e0, bm, p_off_bm, bprobs)
                        ptr_write(ptr_add(top_bm, (mbx_p0 * 4 + bx) * 8), bm)
                        left_bm_p0[(by)] = bm
                        bx = bx + 1
                    by = by + 1
            elif ym == 0:
                vp8e_put(e0, 1, ym_probs[(0)])
                vp8e_put(e0, 0, ym_probs[(1)])
                vp8e_put(e0, 0, ym_probs[(2)])
            elif ym == 1:
                vp8e_put(e0, 1, ym_probs[(0)])
                vp8e_put(e0, 0, ym_probs[(1)])
                vp8e_put(e0, 1, ym_probs[(2)])
            elif ym == 2:
                vp8e_put(e0, 1, ym_probs[(0)])
                vp8e_put(e0, 1, ym_probs[(1)])
                vp8e_put(e0, 0, ym_probs[(3)])
            else:
                vp8e_put(e0, 1, ym_probs[(0)])
                vp8e_put(e0, 1, ym_probs[(1)])
                vp8e_put(e0, 1, ym_probs[(3)])
            if use_bpred == 1 and ym != 4:
                ym_bm := 0
                if ym == 1: ym_bm = 2
                elif ym == 2: ym_bm = 3
                elif ym == 3: ym_bm = 1
                bi0 := 0
                while bi0 < 4:
                    ptr_write(ptr_add(top_bm, (mbx_p0 * 4 + bi0) * 8), ym_bm)
                    left_bm_p0[(bi0)] = ym_bm
                    bi0 = bi0 + 1
            uvm := ptr_read(ptr_add(mb_uvm, mbi * 8))
            if uvm == 0:
                vp8e_put(e0, 0, uvm_probs[(0)])
            elif uvm == 1:
                vp8e_put(e0, 1, uvm_probs[(0)])
                vp8e_put(e0, 0, uvm_probs[(1)])
            elif uvm == 2:
                vp8e_put(e0, 1, uvm_probs[(0)])
                vp8e_put(e0, 1, uvm_probs[(1)])
                vp8e_put(e0, 0, uvm_probs[(2)])
            else:
                vp8e_put(e0, 1, uvm_probs[(0)])
                vp8e_put(e0, 1, uvm_probs[(1)])
                vp8e_put(e0, 1, uvm_probs[(2)])
            mbx_p0 = mbx_p0 + 1
        mby_p0 = mby_p0 + 1
    vp8e_flush(e0)

    p0_len := e0.buf.len
    vp8_sz := 10 + p0_len + e1.buf.len
    vp8_buf := bb_new(vp8_sz)
    ftag := (1 << 4) | (p0_len << 5)
    bb_push(vp8_buf, ftag & 255)
    bb_push(vp8_buf, (ftag >> 8) & 255)
    bb_push(vp8_buf, (ftag >> 16) & 255)
    bb_push(vp8_buf, 157)
    bb_push(vp8_buf, 1)
    bb_push(vp8_buf, 42)
    bb_push_u16le(vp8_buf, w & 16383)
    bb_push_u16le(vp8_buf, h & 16383)
    i := 0
    while i < p0_len:
        bb_push(vp8_buf, ptr_read_u8(ptr_add(e0.buf.data, i)))
        i = i + 1
    i = 0
    while i < e1.buf.len:
        bb_push(vp8_buf, ptr_read_u8(ptr_add(e1.buf.data, i)))
        i = i + 1

    bb_free(e0.buf)
    bb_free(e1.buf)
    mem_free(mb_ym)
    mem_free(mb_uvm)
    mem_free(mb_sk)
    mem_free(top_y)
    mem_free(top_u)
    mem_free(top_v)
    mem_free(top_y2)
    mem_free(res_blk)
    mem_free(dct_blk)
    mem_free(q_blk)
    mem_free(dq_blk)
    mem_free(y2_in)
    mem_free(y2_wht)
    mem_free(y2_q)
    mem_free(y2_dq)
    mem_free(y2_iwht)
    mem_free(tmp_p)
    mem_free(best_p)
    mem_free(all_q)
    mem_free(all_dq)
    mem_free(dp_cost)
    mem_free(dp_lvl)
    mem_free(dp_nxt)
    if two_pass == 1:
        mem_free(mb_q_all)
        mem_free(cnt0)
        mem_free(cnt1)
        mem_free(upd_flags)
    if use_bpred == 1:
        mem_free(mb_bm)
        mem_free(top_bm)
        mem_free(b_rec_tmp)
        mem_free(all_q16)
        mem_free(all_dq16)
    mem_free(y_src)
    mem_free(u_src)
    mem_free(v_src)
    mem_free(y_rec)
    mem_free(u_rec)
    mem_free(v_rec)

    rc := vp8_write_webp_container(out_path, 0, vp8_buf.data, vp8_buf.len, img)
    bb_free(vp8_buf)
    return rc
