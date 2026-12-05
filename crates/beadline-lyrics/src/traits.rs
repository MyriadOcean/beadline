use crate::error::LyricError;
use crate::model::LyricsDocument;

pub trait LyricParser: Send + Sync {
    fn name(&self) -> &'static str;

    fn can_parse(&self, content: &str) -> bool;

    fn parse(&self, content: &str) -> Result<LyricsDocument, LyricError>;
}
