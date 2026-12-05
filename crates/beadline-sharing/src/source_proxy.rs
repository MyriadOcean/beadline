use std::collections::{HashMap, HashSet};
use std::path::Path;
use std::sync::Arc;
use tokio::sync::RwLock;
use uuid::Uuid;

/// Token mapping: opaque token -> (file path, session token, source token).
struct TokenEntry {
    file_path: String,
    session_token: String,
    #[allow(dead_code)]
    source_token: String,
}

/// HTTP source proxy that streams local files via opaque tokens.
///
/// Clients request `GET /source/<token>` and the proxy streams the file
/// with proper Content-Type and Range request support.
pub struct SourceProxy {
    tokens: Arc<RwLock<HashMap<String, TokenEntry>>>,
}

impl SourceProxy {
    pub fn new() -> Self {
        Self {
            tokens: Arc::new(RwLock::new(HashMap::new())),
        }
    }

    /// Generate a proxy URL for a file, scoped to a session.
    pub async fn generate_proxy_url(&self, file_path: &str, session_token: &str) -> String {
        let token = Uuid::new_v4().to_string();
        let entry = TokenEntry {
            file_path: file_path.to_string(),
            session_token: session_token.to_string(),
            source_token: token.clone(),
        };
        self.tokens.write().await.insert(token.clone(), entry);
        token
    }

    /// Validate that a token belongs to the given session and return the file path.
    pub async fn validate_access(&self, token: &str, session_token: &str) -> Option<String> {
        let tokens = self.tokens.read().await;
        tokens.get(token).and_then(|entry| {
            if entry.session_token == session_token {
                Some(entry.file_path.clone())
            } else {
                None
            }
        })
    }

    /// Get file path for a token (no session check — used by the HTTP handler
    /// after session validation has already been performed).
    pub async fn get_file_path(&self, token: &str) -> Option<String> {
        let tokens = self.tokens.read().await;
        tokens.get(token).map(|e| e.file_path.clone())
    }

    /// Remove all tokens for a session.
    pub async fn revoke_session(&self, session_token: &str) {
        let mut tokens = self.tokens.write().await;
        tokens.retain(|_, entry| entry.session_token != session_token);
    }

    /// Keep only the listed tokens (used after rebuilding a provider catalog
    /// so tokens for songs that are no longer shared are revoked).
    pub async fn retain_tokens(&self, keep: &HashSet<String>) {
        let mut tokens = self.tokens.write().await;
        tokens.retain(|token, _| keep.contains(token));
    }

    /// Parse an HTTP Range header into (start, end) byte offsets.
    /// Returns None if the range is invalid or unsatisfiable.
    pub fn parse_range_header(range: &str, file_size: u64) -> Option<(u64, u64)> {
        let range = range.strip_prefix("bytes=")?.trim();

        if let Some(suffix) = range.strip_prefix('-') {
            // Suffix range: bytes=-500 (last 500 bytes)
            let n: u64 = suffix.parse().ok()?;
            if n == 0 || n > file_size {
                return None;
            }
            return Some((file_size - n, file_size - 1));
        }

        let parts: Vec<&str> = range.split('-').collect();
        if parts.len() != 2 {
            return None;
        }

        let start: u64 = parts[0].parse().ok()?;
        let end = if parts[1].is_empty() {
            file_size - 1
        } else {
            parts[1].parse::<u64>().ok()?
        };

        if start > end || start >= file_size {
            return None;
        }

        let end = end.min(file_size - 1);
        Some((start, end))
    }

    /// Map a file extension to a MIME Content-Type.
    pub fn content_type_for_file(path: &str) -> &'static str {
        let ext = Path::new(path)
            .extension()
            .and_then(|e| e.to_str())
            .unwrap_or("")
            .to_lowercase();

        match ext.as_str() {
            "mp3" => "audio/mpeg",
            "flac" => "audio/flac",
            "wav" => "audio/wav",
            "ogg" => "audio/ogg",
            "aac" => "audio/aac",
            "m4a" => "audio/mp4",
            "mp4" => "video/mp4",
            "mkv" => "video/x-matroska",
            "webm" => "video/webm",
            "avi" => "video/x-msvideo",
            "lrc" => "text/plain",
            "txt" => "text/plain",
            "jpg" | "jpeg" => "image/jpeg",
            "png" => "image/png",
            "webp" => "image/webp",
            _ => "application/octet-stream",
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_parse_range_header() {
        // Full range
        assert_eq!(
            SourceProxy::parse_range_header("bytes=0-499", 1000),
            Some((0, 499))
        );
        // Suffix
        assert_eq!(
            SourceProxy::parse_range_header("bytes=-500", 1000),
            Some((500, 999))
        );
        // Open-ended
        assert_eq!(
            SourceProxy::parse_range_header("bytes=500-", 1000),
            Some((500, 999))
        );
        // Past end
        assert_eq!(
            SourceProxy::parse_range_header("bytes=0-2000", 1000),
            Some((0, 999))
        );
        // Invalid
        assert_eq!(SourceProxy::parse_range_header("bytes=", 1000), None);
        assert_eq!(SourceProxy::parse_range_header("invalid", 1000), None);
    }

    #[tokio::test]
    async fn test_retain_tokens_drops_unreferenced() {
        let proxy = SourceProxy::new();
        let keep = proxy.generate_proxy_url("/keep.mp3", "sess-1").await;
        let drop = proxy.generate_proxy_url("/drop.mp3", "sess-1").await;
        proxy.retain_tokens(&HashSet::from([keep.clone()])).await;
        assert!(proxy.get_file_path(&keep).await.is_some());
        assert!(proxy.get_file_path(&drop).await.is_none());
    }

    #[test]
    fn test_content_types() {
        assert_eq!(SourceProxy::content_type_for_file("song.mp3"), "audio/mpeg");
        assert_eq!(SourceProxy::content_type_for_file("video.mp4"), "video/mp4");
        assert_eq!(
            SourceProxy::content_type_for_file("cover.jpg"),
            "image/jpeg"
        );
        assert_eq!(
            SourceProxy::content_type_for_file("lyrics.lrc"),
            "text/plain"
        );
    }

    #[tokio::test]
    async fn test_proxy_url_and_revoke() {
        let proxy = SourceProxy::new();
        let token = proxy
            .generate_proxy_url("/path/to/file.mp3", "sess-1")
            .await;
        assert!(proxy.validate_access(&token, "sess-1").await.is_some());
        assert!(proxy.validate_access(&token, "sess-2").await.is_none());

        proxy.revoke_session("sess-1").await;
        assert!(proxy.validate_access(&token, "sess-1").await.is_none());
    }
}
