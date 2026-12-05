//! FRB API: the lyric layer as a transparent Flutter texture.
//!
//! The in-app player is a single mpv session that owns video, audio and the
//! clock. This module supplies only the lyric layer — rendered by the same
//! [`LyricRenderer`] a cast burns in — so the app draws the same lyrics and
//! style the TV gets without decoding or compositing video here.
//!
//! The layer is premultiplied RGBA (Flutter treats external textures as
//! premultiplied) and mostly transparent; only the rows the renderer touched
//! change between clock updates.

use std::sync::{Arc, Mutex};

use beadline_capture::renderer::{LyricRenderer, RenderConfig, RowRange, StyleConfig};
use beadline_lyrics::model::LyricsDocument;
use irondash_texture::{
    BoxedPixelData, PayloadProvider, PixelData, PixelFormat, SendableTexture, SimplePixelData,
    Texture,
};

use crate::api::cast_api::{style_config, LyricStyle};

/// Padding the cast renderer uses at the frame's own resolution.
const BASE_PADDING_V: f32 = 16.0;
const BASE_PADDING_H: f32 = 24.0;

/// One RGBA buffer in the shape a texture uploads.
struct LayerBuffer {
    width: u32,
    height: u32,
    /// Premultiplied straight-alpha layer, `width * height * 4`.
    rgba: Vec<u8>,
}

impl LayerBuffer {
    fn resize(&mut self, width: u32, height: u32) -> bool {
        if self.width == width && self.height == height {
            return false;
        }
        self.width = width;
        self.height = height;
        self.rgba = vec![0; (width as usize) * (height as usize) * 4];
        true
    }

    /// Drop the whole previous frame. Used when the document, style or
    /// geometry changes: the dirty-row list is reset to empty, so those rows
    /// would otherwise never be cleared and the new line would draw over the
    /// old one.
    fn clear_all(&mut self) {
        self.rgba.fill(0);
    }

    /// Zero the rows the previous frame drew — the renderer only reports the
    /// rows it drew this time, and a cleared row is not necessarily redrawn.
    fn clear_rows(&mut self, rows: &[RowRange]) -> bool {
        let stride = self.width as usize * 4;
        for &(y0, y1) in rows {
            let from = (y0 as usize) * stride;
            let to = ((y1 as usize) * stride).min(self.rgba.len());
            if from < to {
                self.rgba[from..to].fill(0);
            }
        }
        !rows.is_empty()
    }

    /// Premultiply the renderer's straight-alpha rows into the texture buffer.
    fn write_premultiplied(&mut self, layer: &[u8], rows: &[RowRange]) -> bool {
        let stride = self.width as usize * 4;
        for &(y0, y1) in rows {
            let from = (y0 as usize) * stride;
            let to = ((y1 as usize) * stride).min(self.rgba.len());
            if from >= to || to > layer.len() {
                continue;
            }
            for (out, src) in self.rgba[from..to]
                .chunks_exact_mut(4)
                .zip(layer[from..to].chunks_exact(4))
            {
                let a = src[3] as u32;
                match a {
                    0 => out.fill(0),
                    255 => out.copy_from_slice(src),
                    _ => {
                        out[0] = ((src[0] as u32 * a + 127) / 255) as u8;
                        out[1] = ((src[1] as u32 * a + 127) / 255) as u8;
                        out[2] = ((src[2] as u32 * a + 127) / 255) as u8;
                        out[3] = a as u8;
                    }
                }
            }
        }
        !rows.is_empty()
    }
}

struct LayerPixels {
    buffer: Arc<Mutex<LayerBuffer>>,
}

impl PayloadProvider<BoxedPixelData> for LayerPixels {
    fn get_payload(&self) -> BoxedPixelData {
        let (width, height, mut data) = {
            let buffer = self.buffer.lock().expect("lyric layer buffer");
            (buffer.width, buffer.height, buffer.rgba.clone())
        };
        // Until the first render (and if the layer is ever zero-sized) hand
        // Flutter one transparent pixel: a 0x0 payload cannot be wrapped.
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
        SimplePixelData::new_boxed(width as i32, height as i32, data)
    }
}

/// The renderer and the clock it last drew.
struct LayerState {
    renderer: LyricRenderer,
    doc: Option<LyricsDocument>,
    /// Unscaled style, as the cast uses it.
    style: StyleConfig,
    enable_progress: bool,
    lyric_offset_ms: i64,
    /// Logical height of the layer, in pixels.
    height: u32,
    /// Height the layout is authored against; the layer is a uniform scale.
    frame_height: u32,
    position_ms: i64,
    last_rows: Vec<RowRange>,
}

fn layer_scale(frame_height: u32, height: u32) -> f32 {
    if frame_height == 0 {
        1.0
    } else {
        height as f32 / frame_height as f32
    }
}

fn scaled_style(style: &StyleConfig, scale: f32) -> StyleConfig {
    let mut scaled = style.clone();
    scaled.countdown_dot_size *= scale;
    scaled
}

fn geometry(style: &StyleConfig, frame_height: u32, height: u32) -> (f32, f32, f32, StyleConfig) {
    let scale = layer_scale(frame_height, height);
    let font_size = (frame_height.max(1) as f32 / 480.0 * 28.0).clamp(24.0, 96.0) * scale;
    (
        font_size,
        BASE_PADDING_V * scale,
        BASE_PADDING_H * scale,
        scaled_style(style, scale),
    )
}

impl LayerState {
    /// Draw the layer for the current position. Returns whether the texture
    /// changed (a new frame to mark).
    fn render(&mut self, buffer: &Mutex<LayerBuffer>) -> bool {
        let position = self.position_ms - self.lyric_offset_ms;
        let previous = std::mem::take(&mut self.last_rows);
        let Some(doc) = self.doc.as_ref() else {
            let mut buf = buffer.lock().expect("lyric layer buffer");
            return buf.clear_rows(&previous);
        };
        let result =
            self.renderer
                .with_layer(doc, position, self.enable_progress, |layer, rows| {
                    let mut buf = buffer.lock().expect("lyric layer buffer");
                    buf.clear_rows(&previous);
                    buf.write_premultiplied(layer, rows);
                    rows.to_vec()
                });
        match result {
            Ok(rows) => {
                self.last_rows = rows;
                true
            }
            Err(e) => {
                tracing::warn!("lyric layer render failed: {e}");
                false
            }
        }
    }

    fn apply_style(&mut self) {
        let (_, _, _, style) = geometry(&self.style, self.frame_height, self.height);
        self.renderer.set_style(style);
    }
}

/// A live lyric layer. Dropping it releases the texture.
#[flutter_rust_bridge::frb(opaque)]
pub struct LyricsLayerSession {
    texture_id: i64,
    /// Kept on the thread that registered the texture; the engine may hold
    /// payloads past the call (same rule as the display texture).
    texture: Arc<SendableTexture<BoxedPixelData>>,
    state: Mutex<LayerState>,
    buffer: Arc<Mutex<LayerBuffer>>,
}

#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_start(
    engine_handle: i64,
    doc: Option<LyricsDocument>,
    font_data: Vec<u8>,
    style: Option<LyricStyle>,
    lyric_offset_ms: i64,
    width: u32,
    height: u32,
    frame_height: u32,
) -> Result<LyricsLayerSession, String> {
    let enable_progress = style.as_ref().map(|s| s.enable_progress).unwrap_or(true);
    let style = style.map(|s| style_config(&s)).unwrap_or_default();
    let (font_size, padding_v, padding_h, layer_style) = geometry(&style, frame_height, height);
    let renderer = LyricRenderer::new(RenderConfig {
        width,
        height,
        font_data,
        font_size,
        vertical_padding: padding_v,
        horizontal_padding: padding_h,
        style: layer_style,
    })
    .map_err(|e| e.to_string())?;

    let buffer = Arc::new(Mutex::new(LayerBuffer {
        width,
        height,
        rgba: vec![0; (width as usize) * (height as usize) * 4],
    }));
    let provider = Arc::new(LayerPixels {
        buffer: buffer.clone(),
    });
    let texture = Texture::<BoxedPixelData>::new_with_provider(engine_handle, provider)
        .map_err(|e| e.to_string())?;
    let texture_id = texture.id();
    let texture = texture.into_sendable_texture();

    let mut state = LayerState {
        renderer,
        doc,
        style,
        enable_progress,
        lyric_offset_ms,
        height,
        frame_height,
        position_ms: 0,
        last_rows: Vec::new(),
    };
    if state.render(&buffer) {
        texture.mark_frame_available();
    }

    Ok(LyricsLayerSession {
        texture_id,
        texture,
        state: Mutex::new(state),
        buffer,
    })
}

#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_texture_id(session: &LyricsLayerSession) -> i64 {
    session.texture_id
}

/// Draw the layer for `position_ms` on the song timeline.
#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_set_clock(session: &LyricsLayerSession, position_ms: i64) {
    let mut state = session.state.lock().expect("lyric layer state");
    state.position_ms = position_ms;
    if state.render(&session.buffer) {
        session.texture.mark_frame_available();
    }
}

/// Re-geometry the layer for a new pixel size (window resize). The parsed face
/// is reused; nothing is re-parsed or leaked.
#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_resize(
    session: &LyricsLayerSession,
    width: u32,
    height: u32,
    frame_height: u32,
) {
    let mut state = session.state.lock().expect("lyric layer state");
    let (font_size, padding_v, padding_h, style) = geometry(&state.style, frame_height, height);
    state.renderer = state
        .renderer
        .with_geometry(width, height, font_size, padding_v, padding_h);
    state.renderer.set_style(style);
    state.height = height;
    state.frame_height = frame_height;
    state.last_rows.clear();
    let resized = {
        let mut buffer = session.buffer.lock().expect("lyric layer buffer");
        let resized = buffer.resize(width, height);
        buffer.clear_all();
        resized
    };
    if state.render(&session.buffer) || resized {
        session.texture.mark_frame_available();
    }
}

/// Swap the document (lyrics arriving after the layer started, or a new song).
#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_set_document(session: &LyricsLayerSession, doc: Option<LyricsDocument>) {
    let mut state = session.state.lock().expect("lyric layer state");
    state.doc = doc;
    state.last_rows.clear();
    session
        .buffer
        .lock()
        .expect("lyric layer buffer")
        .clear_all();
    if state.render(&session.buffer) {
        session.texture.mark_frame_available();
    }
}

/// Apply a style change (room settings) without re-parsing the face.
#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_set_style(session: &LyricsLayerSession, style: Option<LyricStyle>) {
    let mut state = session.state.lock().expect("lyric layer state");
    state.enable_progress = style.as_ref().map(|s| s.enable_progress).unwrap_or(true);
    state.style = style.map(|s| style_config(&s)).unwrap_or_default();
    state.apply_style();
    state.last_rows.clear();
    session
        .buffer
        .lock()
        .expect("lyric layer buffer")
        .clear_all();
    if state.render(&session.buffer) {
        session.texture.mark_frame_available();
    }
}

#[flutter_rust_bridge::frb(sync)]
pub fn lyrics_layer_stop(session: LyricsLayerSession) {
    drop(session);
}
