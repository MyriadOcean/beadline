//! RGBA downscaling for exports.
//!
//! The cast path never scales (the burnt-in layer matches the source pixel for
//! pixel), but an export may be asked for a smaller frame. Aspect ratio is
//! preserved, dimensions are rounded to even (H.264 4:2:0), and only
//! **downscaling** is allowed — upscaling would invent pixels.

/// Output size for a source scaled to `height` (aspect preserved, even dims,
/// never larger than the source).
pub fn fit_height(sw: u32, sh: u32, height: Option<u32>) -> (u32, u32) {
    let sw = (sw.max(2)) & !1;
    let sh = (sh.max(2)) & !1;
    let Some(h) = height else {
        return (sw, sh);
    };
    if h >= sh {
        return (sw, sh);
    }
    let dh = (h.max(2)) & !1;
    let dw = ((sw as u64 * dh as u64 + sh as u64 / 2) / sh as u64).max(2) as u32;
    let dw = dw & !1;
    if dw >= sw || dw == 0 {
        (sw, sh)
    } else {
        (dw.max(2), dh)
    }
}

/// Box-filter `src` (`sw × sh`, RGBA) into `dst` (`dw × dh`).
///
/// Box filtering is the right downscale for opaque video: every source pixel
/// contributes exactly once, so flat areas stay flat and no ringing is
/// introduced. 1:1 is a plain copy. `dst` is resized as needed.
pub fn scale_rgba(src: &[u8], sw: u32, sh: u32, dst: &mut Vec<u8>, dw: u32, dh: u32) {
    let (sw, sh, dw, dh) = (sw as usize, sh as usize, dw as usize, dh as usize);
    assert_eq!(src.len(), sw * sh * 4, "source buffer size");
    assert!(dw > 0 && dh > 0, "destination must be non-empty");
    dst.clear();
    dst.resize(dw * dh * 4, 0);
    if (dw, dh) == (sw, sh) {
        dst.copy_from_slice(src);
        return;
    }

    // Destination pixel x covers source columns [x0[x], x0[x+1]).
    let mut x0 = vec![0usize; dw + 1];
    for (x, slot) in x0.iter_mut().enumerate().take(dw) {
        *slot = x * sw / dw;
    }
    x0[dw] = sw;
    let mut y0 = vec![0usize; dh + 1];
    for (y, slot) in y0.iter_mut().enumerate().take(dh) {
        *slot = y * sh / dh;
    }
    y0[dh] = sh;

    for y in 0..dh {
        let (ya, yb) = (y0[y], y0[y + 1].max(y0[y] + 1));
        for x in 0..dw {
            let (xa, xb) = (x0[x], x0[x + 1].max(x0[x] + 1));
            let mut acc = [0u64; 4];
            let mut n = 0u64;
            for sy in ya..yb {
                let row = sy * sw * 4;
                for sx in xa..xb {
                    let p = row + sx * 4;
                    for c in 0..4 {
                        acc[c] += u64::from(src[p + c]);
                    }
                    n += 1;
                }
            }
            let o = (y * dw + x) * 4;
            let n = n.max(1);
            for c in 0..4 {
                dst[o + c] = (acc[c] / n) as u8;
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn solid(w: u32, h: u32, rgba: [u8; 4]) -> Vec<u8> {
        let mut v = Vec::with_capacity((w * h * 4) as usize);
        for _ in 0..(w * h) {
            v.extend_from_slice(&rgba);
        }
        v
    }

    #[test]
    fn same_size_is_a_copy() {
        let src = solid(4, 4, [10, 20, 30, 255]);
        let mut dst = Vec::new();
        scale_rgba(&src, 4, 4, &mut dst, 4, 4);
        assert_eq!(dst, src);
    }

    #[test]
    fn downscale_averages_each_box() {
        // 4x2, left half red, right half blue.
        let mut src = Vec::new();
        for _y in 0..2 {
            for x in 0..4 {
                src.extend_from_slice(if x < 2 {
                    &[200, 0, 0, 255]
                } else {
                    &[0, 0, 200, 255]
                });
            }
        }
        let mut dst = Vec::new();
        scale_rgba(&src, 4, 2, &mut dst, 2, 2);
        assert_eq!(dst.len(), 2 * 2 * 4);
        assert_eq!(&dst[0..4], &[200, 0, 0, 255], "left box");
        assert_eq!(&dst[4..8], &[0, 0, 200, 255], "right box");
        assert_eq!(&dst[8..12], &[200, 0, 0, 255], "second row");
    }

    #[test]
    fn fit_height_preserves_aspect_and_evenness() {
        assert_eq!(fit_height(1920, 818, None), (1920, 818));
        assert_eq!(fit_height(1920, 818, Some(720)), (1690, 720));
        // Odd source dims are rounded down to even.
        assert_eq!(fit_height(1921, 819, None), (1920, 818));
        // Never upscales.
        assert_eq!(fit_height(1280, 720, Some(1080)), (1280, 720));
        assert_eq!(fit_height(640, 360, Some(2)), (4, 2));
    }
}
