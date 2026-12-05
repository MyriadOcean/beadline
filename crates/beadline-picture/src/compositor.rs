//! The picture half of the pipeline, without the stream around it.
//!
//! Owns everything that turns a decoded frame plus a lyric position into the
//! picture a viewer sees: the [`LyricRenderer`] (same raster the Flutter
//! widgets are pinned against by the lyric-fidelity gate), the document and
//! live style it reads, and the reused band scratch buffers. No encoder, no
//! muxer, no segmenter, no audio — a display renderer can hold one of these
//! without producing a stream, which is the point of the split.

use std::sync::Arc;

use beadline_capture::renderer::LyricRenderer;
use beadline_lyrics::model::LyricsDocument;

use crate::pipeline::SharedLive;

pub struct Compositor {
    pub(crate) renderer: LyricRenderer,
    pub(crate) renderer_size: (u32, u32),
    pub(crate) doc: Arc<LyricsDocument>,
    pub(crate) live: SharedLive,
    pub(crate) band_rgba: Vec<u8>,
    pub(crate) band_rows: Vec<(u32, u32)>,
}
