//! Room access-code credential handling.
//!
//! The room access code is treated as a **credential**: the host hashes it
//! (salted SHA-256) before it ever reaches server state, and only the salted
//! hash is persisted to disk. Guests send the plaintext code once, over the
//! local WebSocket, during the handshake; the server compares salted hashes
//! and never logs or broadcasts the code itself.
//!
//! Storage layout (kept separate from the `Room` model so the hash can never
//! leak into a broadcast or a `Room` snapshot): a small JSON file
//! `access_code.json` next to `room.json` in the persist directory.

use sha2::{Digest, Sha256};

/// Salted SHA-256 hash of a room access code. The plaintext code is never
/// stored; this struct is all that persists.
#[derive(Debug, Clone, PartialEq, Eq, serde::Serialize, serde::Deserialize)]
pub struct AccessCodeHash {
    /// Hex-encoded random salt (a UUID v4 = 128 bits of randomness).
    pub salt: String,
    /// Hex-encoded SHA-256(salt ":" code).
    pub hash: String,
}

fn hex(bytes: &[u8]) -> String {
    let mut out = String::with_capacity(bytes.len() * 2);
    for b in bytes {
        out.push_str(&format!("{:02x}", b));
    }
    out
}

impl AccessCodeHash {
    /// Hash a plaintext access code with a fresh random salt.
    pub fn from_code(code: &str) -> Self {
        let salt = uuid::Uuid::new_v4().to_string();
        Self {
            hash: Self::digest(code, &salt),
            salt,
        }
    }

    fn digest(code: &str, salt: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(salt.as_bytes());
        hasher.update(b":");
        hasher.update(code.as_bytes());
        hex(&hasher.finalize())
    }

    /// Verify a plaintext code against this salted hash.
    pub fn verify(&self, code: &str) -> bool {
        let candidate = Self::digest(code, &self.salt);
        // Length check first, then full-byte equality. Timing differences are
        // irrelevant for a LAN room code, but this still compares every byte.
        candidate.len() == self.hash.len() && candidate.as_bytes() == self.hash.as_bytes()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn hash_verify_roundtrip() {
        let stored = AccessCodeHash::from_code("secret-room-42");
        assert!(stored.verify("secret-room-42"));
    }

    #[test]
    fn wrong_code_fails() {
        let stored = AccessCodeHash::from_code("secret-room-42");
        assert!(!stored.verify("secret-room-43"));
        assert!(!stored.verify(""));
        assert!(!stored.verify("SECRET-ROOM-42"));
    }

    #[test]
    fn salt_is_unique_per_hash() {
        let a = AccessCodeHash::from_code("same-code");
        let b = AccessCodeHash::from_code("same-code");
        assert_ne!(a.salt, b.salt, "salts must differ");
        assert_ne!(a.hash, b.hash, "hashes must differ with different salts");
        // Both still verify the same code.
        assert!(a.verify("same-code"));
        assert!(b.verify("same-code"));
    }

    #[test]
    fn plaintext_never_appears_in_storage() {
        let stored = AccessCodeHash::from_code("do-not-store-me");
        let json = serde_json::to_string(&stored).unwrap();
        assert!(!json.contains("do-not-store-me"));
        assert!(!json.contains("plaintext"));
        // Only salt + hash fields persist.
        let parsed: serde_json::Value = serde_json::from_str(&json).unwrap();
        assert!(parsed.get("salt").is_some());
        assert!(parsed.get("hash").is_some());
    }

    #[test]
    fn serde_roundtrip() {
        let stored = AccessCodeHash::from_code("roundtrip");
        let json = serde_json::to_string(&stored).unwrap();
        let back: AccessCodeHash = serde_json::from_str(&json).unwrap();
        assert_eq!(stored, back);
        assert!(back.verify("roundtrip"));
    }
}
