//! Persistent rendered-video cache for casting and export.
//!
//! Two artifacts live here, deliberately separate:
//!
//! * A **whole-video rendition** — one faststart MP4 per output height, the
//!   same artifact an export produces. A cast whose target height matches a
//!   rendition serves the file as-is (zero encode work); a smaller TV decodes
//!   the cached MP4, scales and re-encodes it with no lyric render.
//! * A **look-ahead prefix** — the first few seconds of a song, cut into HLS
//!   segments, used only to warm-start the next song on the same cast channel.
//!   It never replaces a whole-video rendition.
//!
//! The store is content-addressed: [`ContentKey`] covers the source file,
//! lyrics, face, every lyric-style field, offsets, accompaniment and the cache
//! schema version. Height is *not* part of the key, so one key can hold a
//! rendition ladder.

pub mod hash;
pub mod key;
pub mod meta;
pub mod store;

/// Bump whenever the rendered bytes would change for the same inputs (pipeline,
/// encoder, lyric renderer, or the `ContentKey` hashing itself). Old entries are
/// then ignored by lookup and reclaimed by eviction.
pub const CACHE_SCHEMA_VERSION: u32 = 2;

pub use key::{AudioIdentity, CodecTag, ContentKey, SourceFingerprint};
pub use meta::{CacheEntry, CacheStats};
pub use store::{CacheHit, CacheSelection, CacheStore, PrefixHit};
