//! Pure planning for a cast: what to serve, at what height, with which audio.
//!
//! Every decision the cast path used to derive inline — serve the file, serve
//! a cached rendition, build a composited stream, downscale for the renderer,
//! mux an accompaniment — is expressed here as a total function of facts that
//! have already been gathered. Nothing in this module performs I/O, reads the
//! clock, or consults the environment, so every table row below is a unit test.
//!
//! The caller (the FFI shell) does the impure half: it probes the file once,
//! asks the renderer for its ceiling, queries the cache, and then dispatches on
//! the [`CastPlan`] returned here. That split is deliberate — the previous
//! shape re-probed the source up to three times per cast and encoded "this came
//! from the cache" by clearing fields on a cloned request, which no test could
//! pin down.

use std::path::{Path, PathBuf};

/// The renderer's advertised picture ceiling, and the height we will actually
/// encode at.
///
/// These differ on purpose: a 4K panel advertises 2160, and a cached 2160
/// rendition can be handed over untouched, but producing a *new* 2160 stream
/// on a phone is not something this pipeline does yet. So the cache is
/// consulted at the renderer's ceiling while the live pipeline is capped.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub struct CastGeometry {
    /// The renderer's ceiling in pixels, even and at least 2.
    pub renderer_height: u32,
    /// The height the live picture pipeline produces, even and at least 2.
    pub pipeline_height: u32,
}

impl CastGeometry {
    /// Geometry for a renderer that advertises `renderer_height`, with the
    /// live pipeline capped at `cap`.
    ///
    /// A renderer smaller than the cap keeps its own height, so a 720p TV
    /// still gets 720p.
    pub const fn with_cap(renderer_height: u32, cap: u32) -> Self {
        let renderer = even_at_least_two(renderer_height);
        let capped = if renderer < even_at_least_two(cap) {
            renderer
        } else {
            even_at_least_two(cap)
        };
        Self {
            renderer_height: renderer,
            pipeline_height: capped,
        }
    }
}

/// Round a height to an even value of at least 2 (H.264 4:2:0 needs even).
const fn even_at_least_two(height: u32) -> u32 {
    let h = if height < 2 { 2 } else { height };
    h & !1
}

/// What the planner knows about the source picture.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SourceShape {
    /// The file could not be probed. Treated as "needs the pipeline": a
    /// refusal from `open` reports the real error, whereas assuming the file
    /// fits could push a 4K file at a 720p TV.
    Unknown,
    /// Probed: the source is `width x height` at `fps`.
    Probed { width: u32, height: u32 },
}

impl SourceShape {
    /// Whether the source has to be resized to fit `height`.
    ///
    /// Mirrors `beadline_picture::scale::fit_height`: only downscaling changes
    /// anything, so a source that already fits is left alone.
    pub fn needs_downscale_to(self, height: u32) -> bool {
        match self {
            SourceShape::Unknown => true,
            SourceShape::Probed {
                width,
                height: source_height,
            } => fits_to(width, source_height, height) != (width, source_height),
        }
    }
}

/// Output size for `width x height` fitted to `limit` (aspect preserved, even
/// dimensions, never upscaled).
///
/// A duplicate of the geometry inside `beadline_picture::scale::fit_height`,
/// kept here so this crate stays free of the decoding dependency. The two are
/// cross-checked by a test in `beadline-picture`.
pub fn fits_to(width: u32, height: u32, limit: u32) -> (u32, u32) {
    let width = even_at_least_two(width);
    let source_height = even_at_least_two(height);
    let limit = even_at_least_two(limit);
    if limit >= source_height {
        return (width, source_height);
    }
    let out_height = limit;
    let scaled = (u64::from(width) * u64::from(out_height) + u64::from(source_height) / 2)
        / u64::from(source_height);
    let out_width = (scaled.max(2) as u32) & !1;
    if out_width >= width || out_width == 0 {
        (width, source_height)
    } else {
        (out_width.max(2), out_height)
    }
}

/// Which audio the cast must carry.
///
/// This is the rule the old code expressed by clearing `audio_path_or_url` on a
/// cached media clone: a cached rendition already has the selected audio muxed
/// in, so passing the path again would mux it twice. As a value it is
/// checkable, and the case that was silently wrong — a *remote* accompaniment,
/// which no cache key can prove — becomes an explicit refusal.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum AudioPlan {
    /// The source's own audio track is what the song unit asked for.
    VideoTrack,
    /// Mux this local file in place of the video's track.
    Mux(PathBuf),
    /// The chosen source already contains the selected audio.
    AlreadyEmbedded,
    /// The song unit selected audio this cast cannot reproduce faithfully.
    Refused(String),
}

/// The audio a song unit selected.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum SelectedAudio {
    /// The video's own track.
    VideoTrack,
    /// A local file the pipeline can demux and mux.
    Local(PathBuf),
    /// A URL: playable by the app, not demuxable by the pipeline.
    Remote(String),
}

impl SelectedAudio {
    /// Classify a `CastMedia::audio_path_or_url` value.
    pub fn from_media_path(path: Option<&str>) -> Self {
        match path {
            None => SelectedAudio::VideoTrack,
            Some("") => SelectedAudio::VideoTrack,
            Some(url) if is_remote(url) => SelectedAudio::Remote(url.to_string()),
            Some(path) => SelectedAudio::Local(PathBuf::from(path)),
        }
    }
}

fn is_remote(path: &str) -> bool {
    path.starts_with("http://") || path.starts_with("https://")
}

/// The cached rendition selected for this cast, if any.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CachedRendition {
    /// A rendition at exactly the height the renderer asked for.
    Exact { path: PathBuf },
    /// The smallest rendition above the requested height, to be downscaled.
    Taller { path: PathBuf, height: u32 },
}

/// What the media server must hand the renderer.
#[derive(Debug, Clone, PartialEq, Eq)]
pub enum CastSource {
    /// The source file, unchanged.
    Direct,
    /// A cached MP4 at the renderer's height, served byte for byte.
    CachedExact { path: PathBuf },
    /// A cached MP4 fed back through the pipeline (scale and re-encode only).
    CachedTaller { path: PathBuf },
    /// The original file, composited by the live picture pipeline.
    Live,
}

impl CastSource {
    /// The file the pipeline or the media server reads from, for the variants
    /// that carry one.
    pub fn cached_path(&self) -> Option<&Path> {
        match self {
            CastSource::CachedExact { path } | CastSource::CachedTaller { path } => Some(path),
            CastSource::Direct | CastSource::Live => None,
        }
    }

    /// Whether a picture pipeline runs for this source.
    pub fn runs_pipeline(&self) -> bool {
        matches!(self, CastSource::CachedTaller { .. } | CastSource::Live)
    }
}

/// The complete decision for one cast.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct CastPlan {
    pub source: CastSource,
    /// The height the pipeline resizes to. `None` when the source is served
    /// at its own size.
    pub pipeline_height: Option<u32>,
    pub audio: AudioPlan,
}

impl CastPlan {
    /// Whether this cast can proceed, or why it cannot.
    pub fn audio_refusal(&self) -> Option<&str> {
        match &self.audio {
            AudioPlan::Refused(reason) => Some(reason),
            _ => None,
        }
    }

    /// The height `beadline_picture::scale::fit_height` should be asked for
    /// when this plan runs a pipeline; `None` when nothing is resized.
    pub fn encode_height(&self) -> Option<u32> {
        if self.source.runs_pipeline() {
            self.pipeline_height
        } else {
            None
        }
    }
}

/// Everything the plan depends on, gathered by the caller.
#[derive(Debug, Clone)]
pub struct CastFacts {
    /// The renderer's ceiling and the live pipeline cap.
    pub geometry: CastGeometry,
    pub shape: SourceShape,
    pub has_lyrics: bool,
    pub audio: SelectedAudio,
    pub cached: Option<CachedRendition>,
    /// Whether this is a local file at all. A remote URL is never decoded,
    /// never cached and never muxed: the renderer fetches it itself.
    pub is_local: bool,
}

/// Decide what to serve for one cast.
///
/// The order of the rules is the whole design:
///
/// 1. A remote source is served directly — nothing else applies to it.
/// 2. A cached rendition at the renderer's exact height wins outright: it is
///    the only case with no decode, no encode and no composite.
/// 3. A taller cached rendition replaces the original as the pipeline input,
///    so the expensive lyric composite is not repeated.
/// 4. Otherwise the original file is composited (lyrics, resize, or both).
/// 5. Audio follows the song unit, and audio a cached file cannot prove is
///    refused rather than replaced by the video's track.
pub fn plan_cast(facts: &CastFacts) -> CastPlan {
    if !facts.is_local {
        return CastPlan {
            source: CastSource::Direct,
            pipeline_height: None,
            audio: AudioPlan::VideoTrack,
        };
    }

    let renderer = facts.geometry.renderer_height;

    if let Some(rendition) = usable_cached(facts.cached.as_ref(), renderer) {
        let some_audio_is_unprovable = matches!(facts.audio, SelectedAudio::Remote(_));
        let (source, pipeline_height) = match rendition {
            CachedRendition::Exact { path } => {
                (CastSource::CachedExact { path: path.clone() }, None)
            }
            CachedRendition::Taller { path, .. } => (
                CastSource::CachedTaller { path: path.clone() },
                Some(facts.geometry.pipeline_height),
            ),
        };
        return CastPlan {
            source,
            pipeline_height,
            audio: if some_audio_is_unprovable {
                match &facts.audio {
                    SelectedAudio::Remote(url) => AudioPlan::Refused(format!(
                        "the selected audio for this song is a remote URL ({url}); a cached \
                         video cannot prove which audio it contains, so it is not served to \
                         the renderer. Use a local audio file for this song, or clear the \
                         video cache."
                    )),
                    // Guarded by `some_audio_is_unprovable`.
                    _ => AudioPlan::AlreadyEmbedded,
                }
            } else {
                AudioPlan::AlreadyEmbedded
            },
        };
    }

    // A running pipeline always encodes inside the pipeline cap, whatever the
    // renderer advertised: the cap is what the phone can sustain, and a 4K
    // panel does not make a phone-side 4K encode cheaper. So the resize target
    // is the capped height, not the renderer's ceiling.
    let height = facts
        .shape
        .needs_downscale_to(facts.geometry.pipeline_height)
        .then_some(facts.geometry.pipeline_height);

    // Selected audio that is not the video's own track *requires* the
    // pipeline: it is the only thing that can mux it. Serving the plain file
    // would leave the TV playing the video's track while the app plays the
    // accompaniment, which is the divergence this rule exists to prevent.
    let audio = match &facts.audio {
        SelectedAudio::VideoTrack => AudioPlan::VideoTrack,
        SelectedAudio::Local(path) => AudioPlan::Mux(path.clone()),
        SelectedAudio::Remote(url) => AudioPlan::Refused(format!(
            "the selected audio is a remote URL ({url}); only a local file can be muxed into \
             the cast stream"
        )),
    };
    let needs_pipeline = facts.has_lyrics || height.is_some() || matches!(audio, AudioPlan::Mux(_));

    CastPlan {
        source: if needs_pipeline {
            CastSource::Live
        } else {
            CastSource::Direct
        },
        pipeline_height: if needs_pipeline { height } else { None },
        audio,
    }
}

/// A cached rendition is usable only when it is not *smaller* than the
/// renderer: a 720 rendition on a 1080 panel would be the upscale the lookup
/// already refuses, and a 1080 rendition on a 2160 panel is a downgrade the
/// user did not ask for.
fn usable_cached(
    cached: Option<&CachedRendition>,
    renderer_height: u32,
) -> Option<&CachedRendition> {
    match cached? {
        exact @ CachedRendition::Exact { .. } => Some(exact),
        taller @ CachedRendition::Taller { height, .. } if *height > renderer_height => {
            Some(taller)
        }
        _ => None,
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn geometry(renderer: u32) -> CastGeometry {
        CastGeometry::with_cap(renderer, 1080)
    }

    fn facts(shape: SourceShape, audio: SelectedAudio) -> CastFacts {
        CastFacts {
            geometry: geometry(1080),
            shape,
            has_lyrics: false,
            audio,
            cached: None,
            is_local: true,
        }
    }

    const FHD: SourceShape = SourceShape::Probed {
        width: 1920,
        height: 1080,
    };
    const UHD: SourceShape = SourceShape::Probed {
        width: 3840,
        height: 2160,
    };

    #[test]
    fn geometry_caps_the_pipeline_but_keeps_the_renderer_ceiling() {
        let g = geometry(2160);
        assert_eq!(g.renderer_height, 2160);
        assert_eq!(g.pipeline_height, 1080);
    }

    #[test]
    fn geometry_ceiling_matches_the_cap_rule() {
        // The rule that used to live in cast_api: 4K and 1440 panels are
        // capped to 1080, a 1080 panel stays 1080, a 720 panel keeps 720,
        // and odd/small values normalise to even, at-least-2.
        assert_eq!(geometry(2160).pipeline_height, 1080);
        assert_eq!(geometry(1440).pipeline_height, 1080);
        assert_eq!(geometry(1080).pipeline_height, 1080);
        assert_eq!(geometry(720).pipeline_height, 720);
        assert_eq!(geometry(0).pipeline_height, 2);
        assert_eq!(geometry(721).pipeline_height, 720);
    }

    #[test]
    fn geometry_keeps_a_smaller_renderer() {
        let g = geometry(720);
        assert_eq!(g.renderer_height, 720);
        assert_eq!(g.pipeline_height, 720);
    }

    #[test]
    fn a_source_that_already_fits_and_carries_no_lyrics_is_served_directly() {
        let plan = plan_cast(&facts(FHD, SelectedAudio::VideoTrack));
        assert_eq!(plan.source, CastSource::Direct);
        assert_eq!(plan.pipeline_height, None);
        assert_eq!(plan.audio, AudioPlan::VideoTrack);
        assert!(plan.audio_refusal().is_none());
    }

    #[test]
    fn a_tall_source_is_downscaled_to_the_pipeline_cap() {
        let plan = plan_cast(&facts(UHD, SelectedAudio::VideoTrack));
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.pipeline_height, Some(1080));
    }

    #[test]
    fn lyrics_force_the_pipeline_at_the_source_size_when_no_resize_is_needed() {
        let mut f = facts(FHD, SelectedAudio::VideoTrack);
        f.has_lyrics = true;
        let plan = plan_cast(&f);
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.pipeline_height, None);
    }

    #[test]
    fn a_local_accompaniment_is_muxed_into_the_live_stream() {
        let mut f = facts(FHD, SelectedAudio::Local(PathBuf::from("/a.m4a")));
        f.has_lyrics = true;
        let plan = plan_cast(&f);
        assert_eq!(plan.audio, AudioPlan::Mux(PathBuf::from("/a.m4a")));
    }

    #[test]
    fn a_local_accompaniment_forces_a_pipeline_so_it_can_be_muxed() {
        // 1080p source on a 1080p renderer with no lyrics would otherwise be
        // served as the plain file — and the TV would play the video's own
        // track while the app played the accompaniment.
        let plan = plan_cast(&facts(FHD, SelectedAudio::Local(PathBuf::from("/a.m4a"))));
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.audio, AudioPlan::Mux(PathBuf::from("/a.m4a")));
        assert!(plan.audio_refusal().is_none());
    }

    #[test]
    fn a_remote_accompaniment_is_refused() {
        let mut f = facts(FHD, SelectedAudio::Remote("https://x/a.m4a".into()));
        f.has_lyrics = true;
        let plan = plan_cast(&f);
        let reason = plan.audio_refusal().expect("remote audio must be refused");
        assert!(reason.contains("remote URL"), "unexpected reason: {reason}");
    }

    #[test]
    fn an_exact_cache_hit_is_served_without_any_pipeline() {
        let mut f = facts(UHD, SelectedAudio::Local(PathBuf::from("/a.m4a")));
        f.cached = Some(CachedRendition::Exact {
            path: PathBuf::from("/cache/1080.mp4"),
        });
        let plan = plan_cast(&f);
        assert_eq!(
            plan.source,
            CastSource::CachedExact {
                path: PathBuf::from("/cache/1080.mp4")
            }
        );
        assert_eq!(plan.pipeline_height, None);
        assert_eq!(plan.audio, AudioPlan::AlreadyEmbedded);
    }

    #[test]
    fn a_taller_cache_entry_feeds_the_pipeline_at_the_cap() {
        let mut f = facts(UHD, SelectedAudio::VideoTrack);
        f.cached = Some(CachedRendition::Taller {
            path: PathBuf::from("/cache/2160.mp4"),
            height: 2160,
        });
        let plan = plan_cast(&f);
        assert_eq!(
            plan.source,
            CastSource::CachedTaller {
                path: PathBuf::from("/cache/2160.mp4")
            }
        );
        assert_eq!(plan.pipeline_height, Some(1080));
        assert_eq!(plan.audio, AudioPlan::AlreadyEmbedded);
    }

    #[test]
    fn a_cache_entry_smaller_than_the_renderer_is_ignored() {
        let mut f = facts(UHD, SelectedAudio::VideoTrack);
        f.cached = Some(CachedRendition::Taller {
            path: PathBuf::from("/cache/1440.mp4"),
            height: 1440,
        });
        f.geometry = geometry(2160);
        let plan = plan_cast(&f);
        // 1440 is not above the 2160 renderer, so the entry is ignored and
        // the source is composited instead — never upscaled from a smaller
        // rendition.
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.encode_height(), Some(1080));
    }

    #[test]
    fn an_uncached_4k_source_on_a_4k_renderer_still_encodes_at_the_cap() {
        let mut f = facts(UHD, SelectedAudio::VideoTrack);
        f.geometry = geometry(2160);
        let plan = plan_cast(&f);
        // A 4K panel does not make a phone-side 4K encode affordable, so an
        // uncached 4K source keeps the capped pipeline. Only a cached 2160
        // rendition (served untouched) reaches the panel at 4K.
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.encode_height(), Some(1080));
    }

    #[test]
    fn a_cached_2160_rendition_reaches_a_4k_renderer_at_4k() {
        let mut f = facts(UHD, SelectedAudio::VideoTrack);
        f.geometry = geometry(2160);
        f.cached = Some(CachedRendition::Exact {
            path: PathBuf::from("/cache/2160.mp4"),
        });
        let plan = plan_cast(&f);
        assert_eq!(
            plan.source,
            CastSource::CachedExact {
                path: PathBuf::from("/cache/2160.mp4")
            }
        );
        assert_eq!(plan.encode_height(), None, "served byte for byte");
    }

    #[test]
    fn a_4k_source_with_lyrics_is_capped_to_the_pipeline_ceiling() {
        let mut f = facts(UHD, SelectedAudio::VideoTrack);
        f.geometry = geometry(2160);
        f.has_lyrics = true;
        let plan = plan_cast(&f);
        assert_eq!(plan.source, CastSource::Live);
        assert_eq!(plan.encode_height(), Some(1080));
    }

    #[test]
    fn a_remote_accompaniment_cannot_be_served_from_a_cached_rendition() {
        let mut f = facts(UHD, SelectedAudio::Remote("https://x/a.m4a".into()));
        f.cached = Some(CachedRendition::Exact {
            path: PathBuf::from("/cache/1080.mp4"),
        });
        let plan = plan_cast(&f);
        assert!(
            plan.audio_refusal().is_some(),
            "a cached file cannot prove it carries a remote accompaniment"
        );
    }

    #[test]
    fn a_remote_source_is_served_directly_with_no_audio_handling() {
        let mut f = facts(UHD, SelectedAudio::Remote("https://x/a.m4a".into()));
        f.is_local = false;
        let plan = plan_cast(&f);
        assert_eq!(plan.source, CastSource::Direct);
        assert_eq!(plan.pipeline_height, None);
        assert_eq!(plan.audio, AudioPlan::VideoTrack);
    }

    #[test]
    fn an_unprobeable_source_is_treated_as_needing_the_pipeline() {
        let plan = plan_cast(&facts(SourceShape::Unknown, SelectedAudio::VideoTrack));
        assert_eq!(plan.source, CastSource::Live);
    }

    #[test]
    fn fits_to_preserves_aspect_and_never_upscales() {
        assert_eq!(fits_to(3840, 2160, 1080), (1920, 1080));
        assert_eq!(fits_to(1920, 1080, 2160), (1920, 1080));
        assert_eq!(fits_to(1280, 720, 1080), (1280, 720));
        assert_eq!(fits_to(1440, 1080, 720), (960, 720));
    }

    #[test]
    fn selecting_audio_classifies_local_and_remote() {
        assert_eq!(
            SelectedAudio::from_media_path(None),
            SelectedAudio::VideoTrack
        );
        assert_eq!(
            SelectedAudio::from_media_path(Some("")),
            SelectedAudio::VideoTrack
        );
        assert_eq!(
            SelectedAudio::from_media_path(Some("/a.m4a")),
            SelectedAudio::Local(PathBuf::from("/a.m4a"))
        );
        assert!(matches!(
            SelectedAudio::from_media_path(Some("https://x/a.m4a")),
            SelectedAudio::Remote(_)
        ));
    }
}
