// Recursive image discovery, extension filtering, sorting and file checks.

import "std/strings.zk"
import "std/sysutil.cl"
import "src/paths.cl"

fn im_is_image_ext(path: string) -> int:
    ext := p_lower_ext(path)
    if ext == ".jpg" or ext == ".jpeg" or ext == ".jpe" or ext == ".jfif":
        return 1
    if ext == ".png" or ext == ".webp" or ext == ".gif" or ext == ".bmp":
        return 1
    if ext == ".tif" or ext == ".tiff" or ext == ".ico":
        return 1
    if ext == ".ppm" or ext == ".pgm" or ext == ".pbm" or ext == ".pnm" or ext == ".svg":
        return 1
    return 0

fn im_skip_name(name: string) -> int:
    if name == "" or name == "." or name == "..":
        return 1
    if name == ".DS_Store" or name == "Thumbs.db":
        return 1
    return 0

fn im_walk(dir: string, exclude_dir: string, recursive: int, &out: vector[string]):
    if fs_is_dir(dir) == 0:
        return
    entries := fs_list_dir(dir)
    i := 0
    while i < list_size(entries):
        name := entries[(i)]
        if im_skip_name(name) == 0:
            full := p_join(dir, name)
            skip := 0
            if exclude_dir != "" and full == exclude_dir:
                skip = 1
            if skip == 0:
                if fs_is_dir(full) == 1:
                    if recursive == 1:
                        im_walk(full, exclude_dir, recursive, out)
                elif im_is_image_ext(full) == 1:
                    list_push(out, full)
        i = i + 1

fn im_sort_strings(&v: vector[string]):
    n := list_size(v)
    i := 1
    while i < n:
        key := v[(i)]
        j := i - 1
        while j >= 0 and v[(j)] > key:
            v[(j + 1)] = v[(j)]
            j = j - 1
        v[(j + 1)] = key
        i = i + 1

fn im_collect_images(input_path: string, exclude_dir: string, recursive: int) -> vector[string]:
    out := vector[string]()
    if fs_is_dir(input_path) == 1:
        im_walk(input_path, exclude_dir, recursive, out)
        im_sort_strings(out)
        return out
    list_push(out, input_path)
    return out
