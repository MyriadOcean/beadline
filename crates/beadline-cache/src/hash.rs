//! Stable hashing for cache keys.
//!
//! `std::collections::hash_map::DefaultHasher` is explicitly not a stability
//! contract across Rust versions, and a key that changes between releases would
//! silently invalidate every cached file. FNV-1a 64 is tiny, deterministic and
//! good enough for content addressing (collisions are handled by the full key
//! comparison in the metadata if they ever matter).

/// FNV-1a 64-bit hash.
pub fn stable_hash(bytes: &[u8]) -> u64 {
    let mut hash: u64 = 0xcbf2_9ce4_8422_2325;
    for &byte in bytes {
        hash ^= u64::from(byte);
        hash = hash.wrapping_mul(0x0000_0100_0000_01b3);
    }
    hash
}

/// Hash a UTF-8 string. Kept separate so callers never forget the encoding.
pub fn hash_str(value: &str) -> u64 {
    stable_hash(value.as_bytes())
}

/// Fold a value into an existing hash in a way that distinguishes field
/// boundaries (length-prefixed, little-endian).
pub fn hash_u64(seed: u64, value: u64) -> u64 {
    let mut bytes = Vec::with_capacity(16);
    bytes.extend_from_slice(&seed.to_le_bytes());
    bytes.extend_from_slice(&value.to_le_bytes());
    stable_hash(&bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn fnv_is_deterministic_and_order_sensitive() {
        assert_eq!(stable_hash(b"beadline"), stable_hash(b"beadline"));
        assert_ne!(stable_hash(b"beadline"), stable_hash(b"beadlinf"));
        assert_ne!(stable_hash(b"ab"), stable_hash(b"ba"));
    }
}
