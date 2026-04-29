use thiserror::Error;

#[derive(Error, Debug)]
pub enum LyricError {
    #[error("TOML header parse error: {0}")]
    Toml(#[from] toml::de::Error),

    #[error("invalid timestamp '{ts}': {msg}")]
    InvalidTimestamp { ts: String, msg: String },

    #[error("required field missing: {0}")]
    MissingField(&'static str),

    #[error("parse error at line {line}: {msg}")]
    Syntax { line: usize, msg: String },

    #[error("{0}")]
    Other(String),
}
