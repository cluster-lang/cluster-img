// Pure-Cluster smart image resizer (area-box downscale, bilinear upscale), crop, and fit modes (contain/cover/fill).

import src.image

fn img_clone(src: RawImage) -> RawImage:
    if src.ok == 0 or src.rgba == null:
        return src
    sz := src.width * src.height * 4
    dst := mem_alloc(sz)
    mut i := 0
    while i < sz:
        ptr_write_u8(ptr_add(dst, i), ptr_read_u8(ptr_add(src.rgba, i)))
        i += 1
    return RawImage(
        ok: 1, width: src.width, height: src.height,
        has_alpha: src.has_alpha, rgba: dst, err: "",
        exif_bytes: src.exif_bytes, iccp_bytes: src.iccp_bytes, xmp_bytes: src.xmp_bytes
    )

fn img_resize_exact(src: RawImage, dw: int, dh: int) -> RawImage:
    if src.ok == 0 or dw <= 0 or dh <= 0:
        return src
    if src.width == dw and src.height == dh:
        return src
    sw := src.width
    sh := src.height
    dst := mem_alloc(dw * dh * 4)

    if dw <= sw and dh <= sh:
        // Area-box resampling for crisp downscaling
        mut dy := 0
        while dy < dh:
            sy0 := dy * sh / dh
            mut sy1 := (dy + 1) * sh / dh
            if sy1 <= sy0:
                sy1 = sy0 + 1
            if sy1 > sh:
                sy1 = sh
            mut dx := 0
            while dx < dw:
                sx0 := dx * sw / dw
                mut sx1 := (dx + 1) * sw / dw
                if sx1 <= sx0:
                    sx1 = sx0 + 1
                if sx1 > sw:
                    sx1 = sw
                mut sr := 0
                mut sg := 0
                mut sb := 0
                mut sa := 0
                mut cnt := 0
                mut sy := sy0
                while sy < sy1:
                    mut sx := sx0
                    while sx < sx1:
                        o := (sy * sw + sx) * 4
                        sr += ptr_read_u8(ptr_add(src.rgba, o)) & 255
                        sg += ptr_read_u8(ptr_add(src.rgba, o + 1)) & 255
                        sb += ptr_read_u8(ptr_add(src.rgba, o + 2)) & 255
                        sa += ptr_read_u8(ptr_add(src.rgba, o + 3)) & 255
                        cnt += 1
                        sx += 1
                    sy += 1
                if cnt < 1:
                    cnt = 1
                half := cnt / 2
                img_px(dst, dy * dw + dx, (sr + half) / cnt, (sg + half) / cnt, (sb + half) / cnt, (sa + half) / cnt)
                dx += 1
            dy += 1
    else:
        // Fixed-point 12-bit bilinear resampling
        mut dy := 0
        while dy < dh:
            fy := if dh > 1: (dy * (sh - 1) * 4096) / (dh - 1) else: 0
            y0 := fy >> 12
            y1 := if y0 + 1 < sh: y0 + 1 else: y0
            wy := fy & 4095
            iwy := 4096 - wy
            mut dx := 0
            while dx < dw:
                fx := if dw > 1: (dx * (sw - 1) * 4096) / (dw - 1) else: 0
                x0 := fx >> 12
                x1 := if x0 + 1 < sw: x0 + 1 else: x0
                wx := fx & 4095
                iwx := 4096 - wx

                o00 := (y0 * sw + x0) * 4
                o10 := (y0 * sw + x1) * 4
                o01 := (y1 * sw + x0) * 4
                o11 := (y1 * sw + x1) * 4

                w00 := (iwx * iwy) >> 12
                w10 := (wx * iwy) >> 12
                w01 := (iwx * wy) >> 12
                w11 := (wx * wy) >> 12

                mut ch := 0
                mut c0 := 0
                mut c1 := 0
                mut c2 := 0
                mut c3 := 0
                while ch < 4:
                    v00 := ptr_read_u8(ptr_add(src.rgba, o00 + ch)) & 255
                    v10 := ptr_read_u8(ptr_add(src.rgba, o10 + ch)) & 255
                    v01 := ptr_read_u8(ptr_add(src.rgba, o01 + ch)) & 255
                    v11 := ptr_read_u8(ptr_add(src.rgba, o11 + ch)) & 255
                    val := (v00 * w00 + v10 * w10 + v01 * w01 + v11 * w11 + 2048) >> 12
                    if ch == 0:
                        c0 = img_clamp8(val)
                    elif ch == 1:
                        c1 = img_clamp8(val)
                    elif ch == 2:
                        c2 = img_clamp8(val)
                    else:
                        c3 = img_clamp8(val)
                    ch += 1
                img_px(dst, dy * dw + dx, c0, c1, c2, c3)
                dx += 1
            dy += 1

    mem_free(src.rgba)
    return RawImage(
        ok: 1, width: dw, height: dh,
        has_alpha: src.has_alpha, rgba: dst, err: "",
        exif_bytes: src.exif_bytes, iccp_bytes: src.iccp_bytes, xmp_bytes: src.xmp_bytes
    )

fn img_crop(src: RawImage, cx: int, cy: int, cw: int, ch: int) -> RawImage:
    if src.ok == 0:
        return src
    mut x0 := if cx < 0: 0 else: cx
    mut y0 := if cy < 0: 0 else: cy
    if x0 >= src.width:
        x0 = src.width - 1
    if y0 >= src.height:
        y0 = src.height - 1
    mut nw := if cw <= 0: src.width - x0 else: cw
    mut nh := if ch <= 0: src.height - y0 else: ch
    if x0 + nw > src.width:
        nw = src.width - x0
    if y0 + nh > src.height:
        nh = src.height - y0
    if nw <= 0 or nh <= 0:
        return src

    dst := mem_alloc(nw * nh * 4)
    mut dy := 0
    while dy < nh:
        mut dx := 0
        while dx < nw:
            so := ((y0 + dy) * src.width + (x0 + dx)) * 4
            do := (dy * nw + dx) * 4
            ptr_write_u8(ptr_add(dst, do), ptr_read_u8(ptr_add(src.rgba, so)))
            ptr_write_u8(ptr_add(dst, do + 1), ptr_read_u8(ptr_add(src.rgba, so + 1)))
            ptr_write_u8(ptr_add(dst, do + 2), ptr_read_u8(ptr_add(src.rgba, so + 2)))
            ptr_write_u8(ptr_add(dst, do + 3), ptr_read_u8(ptr_add(src.rgba, so + 3)))
            dx += 1
        dy += 1
    mem_free(src.rgba)
    return RawImage(
        ok: 1, width: nw, height: nh,
        has_alpha: src.has_alpha, rgba: dst, err: "",
        exif_bytes: src.exif_bytes, iccp_bytes: src.iccp_bytes, xmp_bytes: src.xmp_bytes
    )

fn img_resize_max_width(src: RawImage, max_w: int) -> RawImage:
    if src.ok == 0 or max_w <= 0 or src.width <= max_w:
        return src
    dh := (src.height * max_w + src.width / 2) / src.width
    return img_resize_exact(src, max_w, if dh < 1: 1 else: dh)

fn img_resize_fit(src: RawImage, target_w: int, target_h: int, fit_mode: string, gravity: string, allow_upscale: bool) -> RawImage:
    if src.ok == 0 or (target_w <= 0 and target_h <= 0):
        return src
    sw := src.width
    sh := src.height

    if target_w > 0 and target_h <= 0:
        if (not allow_upscale) and sw <= target_w:
            return src
        dh := (sh * target_w + sw / 2) / sw
        return img_resize_exact(src, target_w, if dh < 1: 1 else: dh)

    if target_h > 0 and target_w <= 0:
        if (not allow_upscale) and sh <= target_h:
            return src
        dw := (sw * target_h + sh / 2) / sh
        return img_resize_exact(src, if dw < 1: 1 else: dw, target_h)

    if fit_mode == "fill":
        if (not allow_upscale) and sw <= target_w and sh <= target_h:
            return src
        return img_resize_exact(src, target_w, target_h)

    if fit_mode == "cover":
        // Scale so image covers target_w x target_h, then crop with gravity
        // Compare sw/sh vs target_w/target_h using cross-multiplication: sw * target_h vs target_w * sh
        mut scaled_w := target_w
        mut scaled_h := target_h
        if sw * target_h > target_w * sh:
            // Wider than target: match height, crop width
            scaled_h = target_h
            scaled_w = (sw * target_h + sh / 2) / sh
            if scaled_w < target_w:
                scaled_w = target_w
        else:
            // Taller than target: match width, crop height
            scaled_w = target_w
            scaled_h = (sh * target_w + sw / 2) / sw
            if scaled_h < target_h:
                scaled_h = target_h
        resized := img_resize_exact(src, scaled_w, scaled_h)
        mut cx := (scaled_w - target_w) / 2
        mut cy := (scaled_h - target_h) / 2
        if gravity == "left":
            cx = 0
        elif gravity == "right":
            cx = scaled_w - target_w
        elif gravity == "top":
            cy = 0
        elif gravity == "bottom":
            cy = scaled_h - target_h
        if cx < 0:
            cx = 0
        if cy < 0:
            cy = 0
        return img_crop(resized, cx, cy, target_w, target_h)

    // Default: "contain" — fit inside target_w x target_h preserving aspect ratio
    mut dw := target_w
    mut dh := (sh * target_w + sw / 2) / sw
    if dh > target_h:
        dh = target_h
        dw = (sw * target_h + sh / 2) / sh
    if dw < 1:
        dw = 1
    if dh < 1:
        dh = 1
    if (not allow_upscale) and sw <= dw and sh <= dh:
        return src
    return img_resize_exact(src, dw, dh)
