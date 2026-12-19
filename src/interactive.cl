// Interactive wizard for cluster-img when launched without CLI arguments.

import std.sysutil
import src.options
import src.paths

fn img_read_line() -> string:
    one := mem_alloc(2)
    mut out := ""
    mut done := false
    while not done:
        n := sys_posix_read(0, one, 1)
        if n <= 0:
            done = true
        else:
            b := ptr_read_u8(one)
            if b == 10:
                done = true
            elif b != 13:
                out = out + chr(b)
    mem_free(one)
    return str_trim(out)

fn read_prompt(label: string, default_val: string) -> string:
    if default_val != "":
        print(label + " [" + default_val + "]: ")
    else:
        print(label + ": ")
    line := img_read_line()
    if line == "":
        return default_val
    return line

fn run_interactive_wizard() -> ImgOptions:
    println("==============================================")
    println("  cluster-img v1.0.0 - Media Pipeline Wizard")
    println("==============================================")
    mut opt := opt_default()

    raw_in := read_prompt("Input file or folder path", "")
    opt.input_path = p_expand_home(p_strip_quotes(raw_in))
    if opt.input_path == "":
        opt.err = "No input path provided."
        return opt

    println("Choose operation:")
    println("  1) Optimize / Convert (WebP/PNG/JPG)")
    println("  2) Responsive thumbnail set (320w, 640w, 1280w)")
    println("  3) Strip EXIF/XMP metadata losslessly")
    println("  4) Minify SVG")
    println("  5) Inspect image metadata & dimensions")
    choice := read_prompt("Select [1-5]", "1")

    if choice == "2":
        opt.mode = "responsive"
        wstr := read_prompt("Widths (comma-separated)", "320,640,1280")
        opt.responsive_widths = opt_parse_int_list(wstr)
        if list_size(opt.responsive_widths) == 0:
            opt.responsive_widths = [320, 640, 1280]
        opt.emit_html = true
    elif choice == "3":
        opt.mode = "strip"
    elif choice == "4":
        opt.mode = "svg-min"
    elif choice == "5":
        opt.mode = "inspect"
        return opt

    if opt.mode == "convert" or opt.mode == "responsive":
        opt.format = str_to_lower(read_prompt("Output format (webp/png/jpg)", "webp"))
        if opt.format == "webp" or opt.format == "jpg":
            opt.quality = opt_parse_int(read_prompt("Quality (1-100)", "82"), 82)
        if opt.mode == "convert":
            w_in := opt_parse_int(read_prompt("Target width px (0 = keep)", "0"), 0)
            h_in := opt_parse_int(read_prompt("Target height px (0 = auto)", "0"), 0)
            opt.width = w_in
            opt.height = h_in
            if w_in > 0 and h_in > 0:
                opt.fit = str_to_lower(read_prompt("Fit mode (contain/cover/fill)", "cover"))
        wm := read_prompt("Watermark text (leave empty to skip)", "")
        if wm != "":
            opt.wm_text = wm
            opt.wm_pos = str_to_lower(read_prompt("Watermark position (br/bl/tr/tl/center/tile)", "br"))

    if fs_is_dir(opt.input_path) == 1:
        opt.out_dir = read_prompt("Output directory (empty = alongside originals)", "")
        opt.recursive = true
    else:
        if opt.mode == "responsive":
            opt.out_dir = read_prompt("Output directory (empty = same folder)", "")
        else:
            opt.out_path = read_prompt("Output file path (empty = auto)", "")

    return opt
