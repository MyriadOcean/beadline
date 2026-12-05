//! The lyric renderer and the software H.264 encoder shared by the cast
//! picture pipeline and the video export.
//!
//! [`renderer`] burns BLRC lyrics into an RGBA layer with the exact geometry
//! and colours the Flutter widgets use (pinned by the lyric-fidelity gate);
//! [`encoder`] is the openh264 software encoder behind the picture pipeline's
//! encoder seam.

pub mod encoder;
pub mod renderer;
