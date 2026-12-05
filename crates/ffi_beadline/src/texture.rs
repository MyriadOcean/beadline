//! The Flutter external texture that shows composed pictures.
//!
//! One `DisplayTexture` is the display path's whole output: the pipeline
//! writes a composed frame into a [`DisplayBuffer`] (see `set_frames_only`),
//! and Flutter rasterizes a copy of it on demand. The pixels are the ones the
//! encoder would have received, so what the screen shows and what a cast
//! burns in cannot disagree.

use std::sync::{Arc, Mutex};

use beadline_picture::display::DisplayBuffer;
use beadline_picture::frames::{ComposedFrame, FrameSink};
use irondash_texture::{
    BoxedPixelData, PayloadProvider, PixelData, PixelFormat, SendableTexture, SimplePixelData,
    Texture,
};

/// Hands Flutter the latest picture. Runs on the raster thread, so it takes a
/// copy: the engine may hold the payload past the call.
struct FramePixels {
    buffer: Arc<Mutex<DisplayBuffer>>,
}

impl PayloadProvider<BoxedPixelData> for FramePixels {
    fn get_payload(&self) -> BoxedPixelData {
        let (width, height, mut data) = {
            let buffer = self.buffer.lock().expect("display buffer");
            let (w, h) = buffer.size();
            (w as i32, h as i32, buffer.rgba().to_vec())
        };
        // The first resolve happens when the `Texture` mounts, before the
        // producer has written anything. A zero-sized payload cannot be
        // wrapped as a texture (Impeller rejects it and logs one engine
        // error per attempt), so lend the widget one transparent pixel until
        // a real frame replaces it.
        let (width, height, mut data) = if width == 0 || height == 0 {
            (1, 1, vec![0, 0, 0, 0])
        } else {
            (width, height, data)
        };
        if matches!(PixelData::FORMAT, PixelFormat::BGRA) {
            for px in data.chunks_exact_mut(4) {
                px.swap(0, 2);
            }
        }
        SimplePixelData::new_boxed(width, height, data)
    }
}

pub struct DisplayTexture {
    buffer: Arc<Mutex<DisplayBuffer>>,
    texture: Arc<SendableTexture<BoxedPixelData>>,
    id: i64,
}

impl DisplayTexture {
    /// `engine_handle` comes from the Flutter engine's plugin registration
    /// (`irondash_engine_context` on the Flutter side).
    pub fn create(engine_handle: i64) -> Result<Self, String> {
        let buffer = Arc::new(Mutex::new(DisplayBuffer::default()));
        let provider = Arc::new(FramePixels {
            buffer: buffer.clone(),
        });
        let texture = Texture::<BoxedPixelData>::new_with_provider(engine_handle, provider)
            .map_err(|e| e.to_string())?;
        let id = texture.id();
        Ok(Self {
            buffer,
            texture: texture.into_sendable_texture(),
            id,
        })
    }

    /// Id to pass to Flutter's `Texture` widget.
    pub fn id(&self) -> i64 {
        self.id
    }

    /// A handle that keeps the platform texture alive. The session holds one
    /// on the thread that created it: the pipeline's sink is dropped on the
    /// producer thread, and irondash requires the texture itself to be
    /// dropped on the run-loop thread that registered it.
    pub fn sendable(&self) -> Arc<SendableTexture<BoxedPixelData>> {
        Arc::clone(&self.texture)
    }
}

impl FrameSink for DisplayTexture {
    fn frame(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32, _pts_us: i64) {
        let wrote = self
            .buffer
            .lock()
            .expect("display buffer")
            .write(frame, width, height);
        if wrote {
            self.texture.mark_frame_available();
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use irondash_texture::PixelDataProvider;

    /// A zero-sized payload cannot be wrapped as a texture — Impeller rejects
    /// it and logs an engine error on every attempt — so the provider must
    /// never hand the engine one, not even before the first frame.
    #[test]
    fn an_empty_buffer_still_yields_a_valid_payload() {
        let pixels = FramePixels {
            buffer: Arc::new(Mutex::new(DisplayBuffer::default())),
        };
        let payload = pixels.get_payload();
        let data = payload.get();
        assert!(
            data.width > 0 && data.height > 0,
            "{}x{}",
            data.width,
            data.height
        );
        assert_eq!(
            data.data.len(),
            (data.width * data.height * 4) as usize,
            "payload must be a whole RGBA picture"
        );
    }
}
