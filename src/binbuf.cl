// Binary byte buffer, file I/O, string-byte, and RGB color parsing helpers.

import std.strings

fn str_byte(s: string, i: int) -> int = ptr_read_u8(ptr_add(str_cstr(s), i)) & 255

fn str_slice(s: string, a: int, b: int) -> string:
    if b <= a:
        return ""
    return substring(s, a, b - a)

extern fn fopen(path: ptr, mode: ptr) -> ptr
extern fn fwrite(buf: ptr, sz: int, cnt: int, fp: ptr) -> int
extern fn fclose(fp: ptr) -> int
extern fn memcpy(dst: ptr, src: ptr, n: int) -> ptr

model BinBuf:
    data: ptr
    len: int
    cap: int

fn bin_new(cap: int) -> BinBuf:
    c := if cap > 64: cap else: 64
    return BinBuf(data: mem_alloc(c), len: 0, cap: c)

fn bin_ensure(&b: BinBuf, need: int):
    if b.len + need <= b.cap:
        return
    mut ncap := b.cap * 2
    while ncap < b.len + need:
        ncap = ncap * 2
    nb := mem_alloc(ncap)
    if b.len > 0:
        memcpy(nb, b.data, b.len)
    mem_free(b.data)
    b.data = nb
    b.cap = ncap

fn bin_push(&b: BinBuf, v: int):
    bin_ensure(&b, 1)
    ptr_write_u8(ptr_add(b.data, b.len), v & 255)
    b.len += 1

fn bin_push_u16be(&b: BinBuf, v: int):
    bin_push(&b, (v >> 8) & 255)
    bin_push(&b, v & 255)

fn bin_push_u32be(&b: BinBuf, v: int):
    bin_push(&b, (v >> 24) & 255)
    bin_push(&b, (v >> 16) & 255)
    bin_push(&b, (v >> 8) & 255)
    bin_push(&b, v & 255)

fn bin_push_u16le(&b: BinBuf, v: int):
    bin_push(&b, v & 255)
    bin_push(&b, (v >> 8) & 255)

fn bin_push_u32le(&b: BinBuf, v: int):
    bin_push(&b, v & 255)
    bin_push(&b, (v >> 8) & 255)
    bin_push(&b, (v >> 16) & 255)
    bin_push(&b, (v >> 24) & 255)

fn bin_push_str(&b: BinBuf, s: string):
    n := str_len(s)
    bin_ensure(&b, n)
    mut i := 0
    while i < n:
        ptr_write_u8(ptr_add(b.data, b.len + i), str_byte(s, i))
        i += 1
    b.len += n

fn bin_write_file(b: BinBuf, path: string) -> bool:
    fp := fopen(str_cstr(path), str_cstr("wb"))
    if fp == null:
        return false
    if b.len > 0:
        written := fwrite(b.data, 1, b.len, fp)
        fclose(fp)
        return written == b.len
    fclose(fp)
    return true

fn bin_free(&b: BinBuf):
    if b.data != null:
        mem_free(b.data)
        b.data = null
        b.len = 0
        b.cap = 0

model RgbColor:
    r: int
    g: int
    b: int
    hex: string

fn hex_digit(c: int) -> int:
    if c >= 48 and c <= 57:
        return c - 48
    if c >= 65 and c <= 70:
        return c - 65 + 10
    if c >= 97 and c <= 102:
        return c - 97 + 10
    return -1

fn parse_hex_color(s: string, def_r: int, def_g: int, def_b: int, def_hex: string) -> RgbColor:
    if str_len(s) == 0:
        return RgbColor(r: def_r, g: def_g, b: def_b, hex: def_hex)
    if s == "black":
        return RgbColor(r: 0, g: 0, b: 0, hex: "#000000")
    if s == "white":
        return RgbColor(r: 255, g: 255, b: 255, hex: "#ffffff")
    if s == "red":
        return RgbColor(r: 220, g: 38, b: 38, hex: "#dc2626")
    if s == "blue":
        return RgbColor(r: 37, g: 99, b: 235, hex: "#2563eb")
    if s == "green":
        return RgbColor(r: 22, g: 163, b: 74, hex: "#16a34a")

    mut start := 0
    if str_byte(s, 0) == 35:
        start = 1
    rem := str_len(s) - start
    if rem == 6:
        r0 := hex_digit(str_byte(s, start))
        r1 := hex_digit(str_byte(s, start + 1))
        g0 := hex_digit(str_byte(s, start + 2))
        g1 := hex_digit(str_byte(s, start + 3))
        b0 := hex_digit(str_byte(s, start + 4))
        b1 := hex_digit(str_byte(s, start + 5))
        if r0 >= 0 and r1 >= 0 and g0 >= 0 and g1 >= 0 and b0 >= 0 and b1 >= 0:
            return RgbColor(
                r: r0 * 16 + r1,
                g: g0 * 16 + g1,
                b: b0 * 16 + b1,
                hex: "#" + str_slice(s, start, start + 6)
            )
    elif rem == 3:
        r0 := hex_digit(str_byte(s, start))
        g0 := hex_digit(str_byte(s, start + 1))
        b0 := hex_digit(str_byte(s, start + 2))
        if r0 >= 0 and g0 >= 0 and b0 >= 0:
            return RgbColor(
                r: r0 * 17,
                g: g0 * 17,
                b: b0 * 17,
                hex: "#" + str_slice(s, start, start + 3)
            )
    return RgbColor(r: def_r, g: def_g, b: def_b, hex: def_hex)
