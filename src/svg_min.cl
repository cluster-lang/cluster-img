// Pure-Cluster SVG Minifier: strips XML prolog, comments, metadata, editor attrs, empty <g>, and extra whitespace.

import std.strbuf
import src.binbuf
import src.image

model SvgMinResult:
    ok: bool
    bytes_in: int
    bytes_out: int
    err: string

fn svg_match_at(s: string, pos: int, pat: string) -> bool:
    plen := str_len(pat)
    if pos < 0 or pos + plen > str_len(s):
        return false
    mut i := 0
    while i < plen:
        if str_byte(s, pos + i) != str_byte(pat, i):
            return false
        i += 1
    return true

fn svg_find_from(s: string, start: int, pat: string) -> int:
    n := str_len(s)
    plen := str_len(pat)
    if plen == 0 or start + plen > n:
        return -1
    mut i := start
    limit := n - plen
    while i <= limit:
        if svg_match_at(s, i, pat):
            return i
        i += 1
    return -1

fn svg_is_ws(b: int) -> bool:
    return b == 32 or b == 9 or b == 10 or b == 13

fn svg_strip_blocks(s: string, open_tok: string, close_tok: string) -> string:
    sb := strbuf_new(256)
    n := str_len(s)
    mut i := 0
    while i < n:
        if svg_match_at(s, i, open_tok):
            end := svg_find_from(s, i + str_len(open_tok), close_tok)
            if end >= 0:
                i = end + str_len(close_tok)
                continue
        strbuf_push(&sb, chr(str_byte(s, i)))
        i += 1
    return strbuf_finish(sb)

fn svg_strip_editor_attrs(s: string) -> string:
    // Removes inkscape:*, sodipodi:*, xmlns:inkscape, xmlns:sodipodi, data-name inside tags
    sb := strbuf_new(256)
    n := str_len(s)
    mut i := 0
    mut in_tag := false
    mut in_quote := 0
    while i < n:
        b := str_byte(s, i)
        if not in_tag:
            if b == 60:
                in_tag = true
            strbuf_push(&sb, chr(b))
            i += 1
            continue

        if in_quote != 0:
            if b == in_quote:
                in_quote = 0
            strbuf_push(&sb, chr(b))
            i += 1
            continue

        if b == 34 or b == 39:
            in_quote = b
            strbuf_push(&sb, chr(b))
            i += 1
            continue
        if b == 62:
            in_tag = false
            strbuf_push(&sb, chr(b))
            i += 1
            continue

        if svg_is_ws(b):
            // Check if next attribute is editor clutter
            mut j := i + 1
            while j < n and svg_is_ws(str_byte(s, j)):
                j += 1
            if svg_match_at(s, j, "inkscape:") or svg_match_at(s, j, "sodipodi:") or svg_match_at(s, j, "xmlns:inkscape=") or svg_match_at(s, j, "xmlns:sodipodi=") or svg_match_at(s, j, "data-name="):
                // Skip attribute name=value
                while j < n and str_byte(s, j) != 61 and str_byte(s, j) != 62:
                    j += 1
                if j < n and str_byte(s, j) == 61:
                    j += 1
                    while j < n and svg_is_ws(str_byte(s, j)):
                        j += 1
                    if j < n and (str_byte(s, j) == 34 or str_byte(s, j) == 39):
                        q := str_byte(s, j)
                        j += 1
                        while j < n and str_byte(s, j) != q:
                            j += 1
                        if j < n:
                            j += 1
                i = j
                continue

        strbuf_push(&sb, chr(b))
        i += 1
    return strbuf_finish(sb)

fn svg_collapse_ws(s: string) -> string:
    sb := strbuf_new(256)
    n := str_len(s)
    mut i := 0
    mut in_quote := 0
    mut prev_ws := false
    mut just_closed_tag := false
    while i < n:
        b := str_byte(s, i)
        if in_quote != 0:
            if b == in_quote:
                in_quote = 0
            strbuf_push(&sb, chr(b))
            prev_ws = false
            just_closed_tag = false
            i += 1
            continue

        if b == 34 or b == 39:
            in_quote = b
            strbuf_push(&sb, chr(b))
            prev_ws = false
            just_closed_tag = false
            i += 1
            continue

        if svg_is_ws(b):
            // Skip whitespace immediately after '>' if next non-ws is '<'
            if just_closed_tag:
                mut k := i
                while k < n and svg_is_ws(str_byte(s, k)):
                    k += 1
                if k < n and str_byte(s, k) == 60:
                    i = k
                    prev_ws = false
                    just_closed_tag = false
                    continue
            if not prev_ws:
                // Peek if next non-ws is '>' or '/>' -> drop space before '>'
                mut k := i
                while k < n and svg_is_ws(str_byte(s, k)):
                    k += 1
                if k < n and (str_byte(s, k) == 62 or svg_match_at(s, k, "/>")):
                    i = k
                    prev_ws = false
                    continue
                strbuf_push(&sb, " ")
                prev_ws = true
            i += 1
            continue

        prev_ws = false
        just_closed_tag = (b == 62)
        strbuf_push(&sb, chr(b))
        i += 1
    return strbuf_finish(sb)

fn svg_strip_empty_groups(s: string) -> string:
    mut cur := s
    mut pass := 0
    while pass < 3:
        sb := strbuf_new(256)
        n := str_len(cur)
        mut i := 0
        mut changed := false
        while i < n:
            if svg_match_at(cur, i, "<g></g>"):
                i += 7
                changed = true
                continue
            if svg_match_at(cur, i, "<g/>"):
                i += 4
                changed = true
                continue
            strbuf_push(&sb, chr(str_byte(cur, i)))
            i += 1
        cur = strbuf_finish(sb)
        if not changed:
            break
        pass += 1
    return cur

fn svg_minify_bytes(src: string) -> string:
    mut s := svg_strip_blocks(src, "<?xml", "?>")
    s = svg_strip_blocks(s, "<!DOCTYPE", ">")
    s = svg_strip_blocks(s, "<!--", "-->")
    s = svg_strip_blocks(s, "<metadata", "</metadata>")
    s = svg_strip_editor_attrs(s)
    s = svg_collapse_ws(s)
    s = svg_strip_empty_groups(s)
    return s

fn svg_minify_file(in_path: string, out_path: string) -> SvgMinResult:
    data := img_read_file(in_path)
    n := str_len(data)
    if n == 0:
        return SvgMinResult(ok: false, bytes_in: 0, bytes_out: 0, err: "unreadable svg file")
    min_s := svg_minify_bytes(data)
    mut b := bin_new(str_len(min_s) + 8)
    bin_push_str(&b, min_s)
    ok := bin_write_file(b, out_path)
    olen := b.len
    bin_free(&b)
    if not ok:
        return SvgMinResult(ok: false, bytes_in: n, bytes_out: 0, err: "failed to write output svg")
    return SvgMinResult(ok: true, bytes_in: n, bytes_out: olen, err: "")
