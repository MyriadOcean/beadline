//! The composed-frame seam.
//!
//! The pipeline composites **in YUV420, band-limited**, and hands those planes
//! straight to the encoder (`FrameEncoder::takes_yuv`). [`FrameSink`] observes
//! those exact bytes, immediately before encoding. The display path will
//! upload the same planes as a texture, so the screen and the stream cannot
//! drift apart by construction — no second renderer, no YUV→RGBA round trip
//! for the picture.
//!
//! Callers that need RGBA (a platform without a YUV texture path) convert
//! themselves; the band the renderer touched is the only part that changed,
//! so a full-frame conversion there would be pure waste.

use crate::yuvconv::Yuv420;

/// The composed picture, in whatever shape the decoder delivered.
///
/// Hardware decoders hand over planes (`Yuv`), software decoders a converted
/// RGBA buffer (`Rgba`). Both are the encoder's exact input; a display sink
/// uploads them as they are rather than forcing one shape.
pub enum ComposedFrame<'a> {
    Yuv(&'a Yuv420),
    Rgba(&'a [u8]),
}

/// Receives each composed picture before it is encoded.
///
/// Called on the pipeline's compute thread once per produced frame, in
/// presentation order. Implementations must not block: `yuv` borrows buffers
/// the pipeline reuses immediately after the call, so keeping a frame means
/// copying its planes.
pub trait FrameSink: Send {
    fn frame(&mut self, frame: ComposedFrame<'_>, width: u32, height: u32, pts_us: i64);
}
