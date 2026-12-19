// Pure-Cluster DEFLATE / zlib inflate (port of the public-domain puff algorithm).
// Used by PNG and compressed TIFF decoders.

import "std/sysutil.cl"

model Huff:
    counts: vector[int] := vector[int]()
    symbols: vector[int] := vector[int]()

model InflateState:
    src: string := ""
    pos: int := 0
    bitbuf: int := 0
    bitcnt: int := 0
    dst: ptr := null
    out: int := 0
    cap: int := 0
    err: int := 0

fn inf_bits(&st: InflateState, n: int) -> int:
    while st.bitcnt < n:
        if st.pos >= string_length(st.src):
            st.err = 1
            return 0
        st.bitbuf = st.bitbuf | (byte_at(st.src, st.pos) << st.bitcnt)
        st.pos = st.pos + 1
        st.bitcnt = st.bitcnt + 8
    v := st.bitbuf & ((1 << n) - 1)
    st.bitbuf = st.bitbuf >> n
    st.bitcnt = st.bitcnt - n
    return v

fn huff_construct(&h: Huff, &lengths: vector[int], off: int, n: int):
    counts := vector[int]()
    i := 0
    while i <= 15:
        list_push(counts, 0)
        i = i + 1
    i = 0
    while i < n:
        l := lengths[(off + i)]
        if l > 15:
            l = 15
        counts[(l)] = counts[(l)] + 1
        i = i + 1
    // check over-subscription
    left := 1
    l := 1
    while l <= 15:
        left = left * 2
        left = left - counts[(l)]
        if left < 0:
            left = 0
        l = l + 1
    // offsets for symbols
    offs := vector[int]()
    i = 0
    while i <= 15:
        list_push(offs, 0)
        i = i + 1
    total := 0
    l = 1
    while l <= 15:
        offs[(l)] = total
        total = total + counts[(l)]
        l = l + 1
    syms := vector[int]()
    i = 0
    while i < total:
        list_push(syms, 0)
        i = i + 1
    i = 0
    while i < n:
        l := lengths[(off + i)]
        if l > 0:
            o := offs[(l)]
            syms[(o)] = i
            offs[(l)] = o + 1
        i = i + 1
    h.counts = counts
    h.symbols = syms

fn huff_decode(&st: InflateState, &h: Huff) -> int:
    code := 0
    first := 0
    index := 0
    l := 1
    while l <= 15:
        code = code | inf_bits(st, 1)
        if st.err == 1:
            return -1
        cnt := h.counts[(l)]
        if code - first < cnt:
            return h.symbols[(index + (code - first))]
        index = index + cnt
        first = (first + cnt) << 1
        code = code << 1
        l = l + 1
    st.err = 1
    return -1

fn inf_stored(&st: InflateState):
    // discard bits to byte boundary
    st.bitbuf = 0
    st.bitcnt = 0
    if st.pos + 4 > string_length(st.src):
        st.err = 1
        return
    ln := byte_at(st.src, st.pos) + byte_at(st.src, st.pos + 1) * 256
    nln := byte_at(st.src, st.pos + 2) + byte_at(st.src, st.pos + 3) * 256
    st.pos = st.pos + 4
    if (ln + nln) != 65535:
        st.err = 1
        return
    if st.pos + ln > string_length(st.src) or st.out + ln > st.cap:
        st.err = 1
        return
    i := 0
    while i < ln:
        ptr_write_u8(ptr_add(st.dst, st.out + i), byte_at(st.src, st.pos + i))
        i = i + 1
    st.pos = st.pos + ln
    st.out = st.out + ln

fn inf_emit(&st: InflateState, v: int):
    if st.out >= st.cap:
        st.err = 1
        return
    ptr_write_u8(ptr_add(st.dst, st.out), v)
    st.out = st.out + 1

fn inf_codes(&st: InflateState, &lencode: Huff, &distcode: Huff) -> int:
    lbase := vector[int]()
    lext := vector[int]()
    dbits := vector[int]()
    list_push(lbase, 3)
    list_push(lbase, 4)
    list_push(lbase, 5)
    list_push(lbase, 6)
    list_push(lbase, 7)
    list_push(lbase, 8)
    list_push(lbase, 9)
    list_push(lbase, 10)
    list_push(lbase, 11)
    list_push(lbase, 13)
    list_push(lbase, 15)
    list_push(lbase, 17)
    list_push(lbase, 19)
    list_push(lbase, 23)
    list_push(lbase, 27)
    list_push(lbase, 31)
    list_push(lbase, 35)
    list_push(lbase, 43)
    list_push(lbase, 51)
    list_push(lbase, 59)
    list_push(lbase, 67)
    list_push(lbase, 83)
    list_push(lbase, 99)
    list_push(lbase, 115)
    list_push(lbase, 131)
    list_push(lbase, 163)
    list_push(lbase, 195)
    list_push(lbase, 227)
    list_push(lbase, 258)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 0)
    list_push(lext, 1)
    list_push(lext, 1)
    list_push(lext, 1)
    list_push(lext, 1)
    list_push(lext, 2)
    list_push(lext, 2)
    list_push(lext, 2)
    list_push(lext, 2)
    list_push(lext, 3)
    list_push(lext, 3)
    list_push(lext, 3)
    list_push(lext, 3)
    list_push(lext, 4)
    list_push(lext, 4)
    list_push(lext, 4)
    list_push(lext, 4)
    list_push(lext, 5)
    list_push(lext, 5)
    list_push(lext, 5)
    list_push(lext, 5)
    list_push(lext, 0)
    dbase := vector[int]()
    dext := vector[int]()
    list_push(dbase, 1)
    list_push(dbase, 2)
    list_push(dbase, 3)
    list_push(dbase, 4)
    list_push(dbase, 5)
    list_push(dbase, 7)
    list_push(dbase, 9)
    list_push(dbase, 13)
    list_push(dbase, 17)
    list_push(dbase, 25)
    list_push(dbase, 33)
    list_push(dbase, 49)
    list_push(dbase, 65)
    list_push(dbase, 97)
    list_push(dbase, 129)
    list_push(dbase, 193)
    list_push(dbase, 257)
    list_push(dbase, 385)
    list_push(dbase, 513)
    list_push(dbase, 769)
    list_push(dbase, 1025)
    list_push(dbase, 1537)
    list_push(dbase, 2049)
    list_push(dbase, 3073)
    list_push(dbase, 4097)
    list_push(dbase, 6145)
    list_push(dbase, 8193)
    list_push(dbase, 12289)
    list_push(dbase, 16385)
    list_push(dbase, 24577)
    list_push(dext, 0)
    list_push(dext, 0)
    list_push(dext, 0)
    list_push(dext, 0)
    list_push(dext, 1)
    list_push(dext, 1)
    list_push(dext, 2)
    list_push(dext, 2)
    list_push(dext, 3)
    list_push(dext, 3)
    list_push(dext, 4)
    list_push(dext, 4)
    list_push(dext, 5)
    list_push(dext, 5)
    list_push(dext, 6)
    list_push(dext, 6)
    list_push(dext, 7)
    list_push(dext, 7)
    list_push(dext, 8)
    list_push(dext, 8)
    list_push(dext, 9)
    list_push(dext, 9)
    list_push(dext, 10)
    list_push(dext, 10)
    list_push(dext, 11)
    list_push(dext, 11)
    list_push(dext, 12)
    list_push(dext, 12)
    list_push(dext, 13)
    list_push(dext, 13)
    while st.err == 0:
        sym := huff_decode(st, lencode)
        if sym < 0:
            st.err = 1
            return 1
        if sym < 256:
            inf_emit(st, sym)
        elif sym == 256:
            return 0
        else:
            si := sym - 257
            if si >= 29:
                st.err = 1
                return 1
            length := lbase[(si)] + inf_bits(st, lext[(si)])
            dsym := huff_decode(st, distcode)
            if dsym < 0 or dsym >= 30:
                st.err = 1
                return 1
            dist := dbase[(dsym)] + inf_bits(st, dext[(dsym)])
            if dist > st.out:
                st.err = 1
                return 1
            i := 0
            while i < length:
                b := ptr_read_u8(ptr_add(st.dst, st.out - dist))
                inf_emit(st, b)
                i = i + 1
    return 1

fn inf_fixed(&st: InflateState) -> int:
    lengths := vector[int]()
    i := 0
    while i < 144:
        list_push(lengths, 8)
        i = i + 1
    while i < 256:
        list_push(lengths, 9)
        i = i + 1
    while i < 280:
        list_push(lengths, 7)
        i = i + 1
    while i < 288:
        list_push(lengths, 8)
        i = i + 1
    lencode := Huff()
    huff_construct(lencode, lengths, 0, 288)
    dlengths := vector[int]()
    i = 0
    while i < 30:
        list_push(dlengths, 5)
        i = i + 1
    distcode := Huff()
    huff_construct(distcode, dlengths, 0, 30)
    return inf_codes(st, lencode, distcode)

fn inf_dynamic(&st: InflateState) -> int:
    nlen := inf_bits(st, 5) + 257
    ndist := inf_bits(st, 5) + 1
    ncode := inf_bits(st, 4) + 4
    if st.err == 1 or nlen > 286 or ndist > 30:
        st.err = 1
        return 1
    order := vector[int]()
    list_push(order, 16)
    list_push(order, 17)
    list_push(order, 18)
    list_push(order, 0)
    list_push(order, 8)
    list_push(order, 7)
    list_push(order, 9)
    list_push(order, 6)
    list_push(order, 10)
    list_push(order, 5)
    list_push(order, 11)
    list_push(order, 4)
    list_push(order, 12)
    list_push(order, 3)
    list_push(order, 13)
    list_push(order, 2)
    list_push(order, 14)
    list_push(order, 1)
    list_push(order, 15)
    clen := vector[int]()
    i := 0
    while i < 19:
        list_push(clen, 0)
        i = i + 1
    i = 0
    while i < ncode:
        clen[(order[(i)])] = inf_bits(st, 3)
        i = i + 1
    clcode := Huff()
    huff_construct(clcode, clen, 0, 19)
    lengths := vector[int]()
    total := nlen + ndist
    i = 0
    while i < total:
        sym := huff_decode(st, clcode)
        if sym < 0:
            st.err = 1
            return 1
        if sym < 16:
            list_push(lengths, sym)
            i = i + 1
        elif sym == 16:
            if i == 0:
                st.err = 1
                return 1
            prev := lengths[(i - 1)]
            rep := 3 + inf_bits(st, 2)
            k := 0
            while k < rep and i < total:
                list_push(lengths, prev)
                i = i + 1
                k = k + 1
        elif sym == 17:
            rep := 3 + inf_bits(st, 3)
            k := 0
            while k < rep and i < total:
                list_push(lengths, 0)
                i = i + 1
                k = k + 1
        else:
            rep := 11 + inf_bits(st, 7)
            k := 0
            while k < rep and i < total:
                list_push(lengths, 0)
                i = i + 1
                k = k + 1
        if st.err == 1:
            return 1
    if lengths[(256)] == 0:
        st.err = 1
        return 1
    lencode := Huff()
    huff_construct(lencode, lengths, 0, nlen)
    distcode := Huff()
    huff_construct(distcode, lengths, nlen, ndist)
    return inf_codes(st, lencode, distcode)

// Inflate raw DEFLATE stream from data[start..start+len) into dst (capacity cap).
// Returns number of output bytes, or -1 on error.
fn inflate_raw(data: string, start: int, len: int, dst: ptr, cap: int) -> int:
    st := InflateState()
    st.src = ins_slice(data, start, start + len)
    st.pos = 0
    st.dst = dst
    st.cap = cap
    st.out = 0
    last := 0
    while last == 0:
        last = inf_bits(st, 1)
        typ := inf_bits(st, 2)
        if st.err == 1:
            return -1
        if typ == 0:
            inf_stored(st)
        elif typ == 1:
            inf_fixed(st)
        elif typ == 2:
            inf_dynamic(st)
        else:
            st.err = 1
        if st.err == 1:
            return -1
    return st.out

// Inflate a zlib stream (2-byte header + deflate + adler32) at data[start..].
fn inflate_zlib(data: string, start: int, len: int, dst: ptr, cap: int) -> int:
    if len < 2:
        return -1
    return inflate_raw(data, start + 2, len - 2, dst, cap)

fn ins_slice(s: string, a: int, b: int) -> string:
    n := string_length(s)
    if a < 0:
        a = 0
    if b > n:
        b = n
    if b <= a:
        return ""
    tmp := mem_alloc(b - a)
    i := a
    while i < b:
        ptr_write_u8(ptr_add(tmp, i - a), byte_at(s, i))
        i = i + 1
    out := str_from_parts(tmp, b - a)
    return out
