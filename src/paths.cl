// Path and string helpers for image-to-webp.

import "std/sysutil.cl"
import "std/strings.zk"

fn p_join(a: string, b: string) -> string:
    if a == "":
        return b
    if b == "":
        return a
    an := string_length(a)
    if byte_at(a, an - 1) == 47:
        return a + b
    return a + "/" + b

// POSIX-style basename matching Node path.basename on Linux.
fn p_basename(path: string) -> string:
    n := string_length(path)
    if n == 0:
        return ""
    end := n
    while end > 1 and byte_at(path, end - 1) == 47:
        end = end - 1
    i := end - 1
    while i >= 0:
        if byte_at(path, i) == 47:
            return substring(path, i + 1, end - i - 1)
        i = i - 1
    return substring(path, 0, end)

fn p_dirname(path: string) -> string:
    n := string_length(path)
    if n == 0:
        return "."
    end := n
    while end > 1 and byte_at(path, end - 1) == 47:
        end = end - 1
    i := end - 1
    while i >= 0:
        if byte_at(path, i) == 47:
            if i == 0:
                return "/"
            return substring(path, 0, i)
        i = i - 1
    return "."

// Node-style path.extname: dotfiles without another dot have no extension.
fn p_extname(path: string) -> string:
    base := p_basename(path)
    blen := string_length(base)
    if blen == 0:
        return ""
    i := blen - 1
    while i > 0:
        if byte_at(base, i) == 46:
            return substring(base, i, blen - i)
        i = i - 1
    return ""

fn p_strip_extname(base: string, ext: string) -> string:
    if ext == "":
        return base
    elen := string_length(ext)
    blen := string_length(base)
    if elen > blen:
        return base
    return substring(base, 0, blen - elen)

fn p_stem(path: string) -> string:
    base := p_basename(path)
    ext := p_extname(base)
    return p_strip_extname(base, ext)

fn p_strip_trailing_slashes(path: string) -> string:
    n := string_length(path)
    end := n
    while end > 1 and byte_at(path, end - 1) == 47:
        end = end - 1
    return substring(path, 0, end)

fn p_with_webp_ext(path: string) -> string:
    base := p_basename(path)
    ext := p_extname(base)
    stem := p_strip_extname(base, ext)
    return stem + ".webp"

// Converts "dir/sub/photo.jpg" -> "dir/sub/photo.webp" (preserves directories).
fn p_webp_preserve_dirs(path: string) -> string:
    d := p_dirname(path)
    name := p_with_webp_ext(path)
    if d == "." or d == "":
        return name
    return p_join(d, name)

fn p_relative(full: string, root: string) -> string:
    r := p_strip_trailing_slashes(root)
    if r == "/":
        if p_starts_with(full, "/") == 1:
            return substring(full, 1, string_length(full) - 1)
        return full
    pref := r + "/"
    if p_starts_with(full, pref) == 1:
        return substring(full, string_length(pref), string_length(full) - string_length(pref))
    return full

fn p_lower_ext(path: string) -> string:
    return str_to_lower(p_extname(path))

fn p_is_abs(path: string) -> int:
    if string_length(path) > 0 and byte_at(path, 0) == 47:
        return 1
    return 0

fn p_starts_with(s: string, pref: string) -> int:
    plen := string_length(pref)
    if string_length(s) < plen:
        return 0
    if plen == 0:
        return 1
    if substring(s, 0, plen) == pref:
        return 1
    return 0

fn p_ends_with(s: string, suf: string) -> int:
    slen := string_length(s)
    plen := string_length(suf)
    if slen < plen:
        return 0
    if plen == 0:
        return 1
    if substring(s, slen - plen, plen) == suf:
        return 1
    return 0

fn p_file_size(path: string) -> int:
    fd := sys_posix_open_ro(path)
    if fd < 0:
        return -1
    sz := sys_posix_lseek(fd, 0, 2)
    sys_posix_close(fd)
    return sz

fn p_shell_quote(s: string) -> string:
    out := "'"
    i := 0
    n := string_length(s)
    while i < n:
        b := byte_at(s, i)
        if b == 39:
            out = out + "'" + chr(92) + "''"
        else:
            out = out + chr(b)
        i = i + 1
    return out + "'"

fn p_abs_from_cwd(path: string) -> string:
    if p_is_abs(path) == 1:
        return p_strip_trailing_slashes(path)
    cwd := sys_cwd()
    if cwd == "":
        return p_strip_trailing_slashes(path)
    return p_strip_trailing_slashes(p_join(cwd, path))

fn p_expand_home(path: string) -> string:
    if path == "~":
        home := sys_env_get("HOME")
        if home != "":
            return home
        return path
    if p_starts_with(path, "~/") == 1:
        home := sys_env_get("HOME")
        if home != "":
            return home + substring(path, 1, string_length(path) - 1)
    return path

fn p_strip_quotes(path: string) -> string:
    n := string_length(path)
    if n >= 2:
        first := byte_at(path, 0)
        last := byte_at(path, n - 1)
        if (first == 34 and last == 34) or (first == 39 and last == 39):
            return substring(path, 1, n - 2)
    return path
