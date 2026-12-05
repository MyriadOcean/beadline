//! The display sink's pixel buffer.
//!
//! A [`DisplayBuffer`] holds one composed picture in the shape a texture
//! uploads (straight RGBA, `width * height * 4`), and knows when it changed so
//! the platform side can skip an upload for a repeated frame. Hardware
//! decoders hand over YUV planes, so the conversion lives here — once, at the
//! boundary — exactly as the plan allows for the first RGBA landing.
//!
//! Nothing here knows about Flutter, textures or threads: the FFI side wraps
//! it in a mutex and hands `rgba()` to the engine between `version()` reads.

use crate::frames::ComposedFrame;
use crate::yuvconv::yuv420_to_rgba;

#[derive(Default)]
pub struct DisplayBuffer {
    width: u32,
    height: u32,
    rgba: Vec<u8>,
    version: u64,
}

impl DisplayBuffer {
    /// Copy `frame` in, converting planes if that is what the decoder gave.
    /// Returns `false` when the frame carries nothing to show.
    pub fn write(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32) -> bool {
        self.width = width;
        self.height = height;
        match frame {
            ComposedFrame::Rgba(rgba) => {
                self.rgba.clear();
                self.rgba.extend_from_slice(rgba);
            }
            ComposedFrame::Yuv(yuv) => {
                let wanted = (width as usize) * (height as usize) * 4;
                if self.rgba.len() != wanted {
                    self.rgba.resize(wanted, 0);
                }
                yuv420_to_rgba(
                    &yuv.y,
                    &yuv.chroma_view(),
                    yuv.y_stride,
                    width as usize,
                    height as usize,
                    &mut self.rgba,
                );
            }
        }
        if self.rgba.is_empty() {
            return false;
        }
        self.version = self.version.wrapping_add(1);
        true
    }

    /// Size of the picture, once known. `(0, 0)` before the first plane-shaped
    /// frame — the RGBA path reads its size from the sink's dimensions.
    pub fn size(&self) -> (u32, u32) {
        (self.width, self.height)
    }

    pub fn rgba(&self) -> &[u8] {
        &self.rgba
    }

    /// Monotonic counter: a texture reads it to know whether anything was
    /// written since it last uploaded.
    pub fn version(&self) -> u64 {
        self.version
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::yuvconv::Yuv420;

    fn grey_yuv(w: u32, h: u32, luma: u8) -> Yuv420 {
        let mut yuv = Yuv420::default();
        yuv.resize_to(w, h, w as usize, false);
        yuv.y.fill(luma);
        yuv
    }

    #[test]
    fn a_plane_frame_is_converted_once_and_bumps_the_version() {
        let mut buf = DisplayBuffer::default();
        assert_eq!(buf.version(), 0);
        assert!(buf.write(ComposedFrame::Yuv(&grey_yuv(8, 4, 235)), 8, 4));
        assert_eq!(buf.version(), 1);
        assert_eq!(buf.size(), (8, 4));
        assert_eq!(buf.rgba().len(), 8 * 4 * 4);
        // Neutral chroma at luma 235 is near-white.
        assert!(buf.rgba()[0] > 220, "got {}", buf.rgba()[0]);
        assert!(buf.write(ComposedFrame::Yuv(&grey_yuv(8, 4, 16)), 8, 4));
        assert_eq!(buf.version(), 2);
        assert!(buf.rgba()[0] < 40, "got {}", buf.rgba()[0]);
    }

    #[test]
    fn an_empty_rgba_frame_writes_nothing() {
        let mut buf = DisplayBuffer::default();
        assert!(!buf.write(ComposedFrame::Rgba(&[]), 0, 0));
        assert_eq!(buf.version(), 0);
    }
}
