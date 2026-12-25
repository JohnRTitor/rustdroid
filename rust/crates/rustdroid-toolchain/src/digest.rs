//! Validated SHA-256 digests.

use std::{fmt, str::FromStr};

use thiserror::Error;

/// The length of a hexadecimal SHA-256 digest.
const HEX_LEN: usize = 64;

/// A hexadecimal SHA-256 digest of an archive.
///
/// Parsing validates the digest once at the boundary: a value that reaches
/// this type is always 64 hexadecimal characters, so the downloader and the
/// installer can compare, name partial files and hash bytes without
/// re-checking the text.
#[derive(Debug, Clone, PartialEq, Eq)]
pub struct Sha256Digest(String);

/// The reason a digest was rejected.
#[derive(Debug, Error, PartialEq, Eq)]
pub enum DigestError {
    /// No digest was provided.
    #[error("The expected SHA-256 digest is empty: refusing to verify against nothing")]
    Empty,
    /// The digest is not 64 hexadecimal characters.
    #[error("Invalid expected SHA-256 checksum '{0}': expected {HEX_LEN} hexadecimal characters")]
    Malformed(String),
}

impl Sha256Digest {
    /// The lowercase hexadecimal text of the digest.
    #[must_use]
    pub fn as_str(&self) -> &str {
        &self.0
    }

    /// The first [len] characters of the digest, for naming partial files.
    #[must_use]
    pub fn prefix(&self, len: usize) -> &str {
        &self.0[..len.min(HEX_LEN)]
    }

    /// Whether [hex] (the lowercase hex of a computed digest) matches this one.
    #[must_use]
    pub fn matches(&self, hex: &str) -> bool {
        hex.eq_ignore_ascii_case(&self.0)
    }
}

impl fmt::Display for Sha256Digest {
    fn fmt(&self, formatter: &mut fmt::Formatter<'_>) -> fmt::Result {
        formatter.write_str(&self.0)
    }
}

impl FromStr for Sha256Digest {
    type Err = DigestError;

    fn from_str(value: &str) -> Result<Self, Self::Err> {
        let trimmed = value.trim();
        if trimmed.is_empty() {
            return Err(DigestError::Empty);
        }
        let mut bytes = [0u8; HEX_LEN / 2];
        if hex::decode_to_slice(trimmed, &mut bytes).is_err() {
            return Err(DigestError::Malformed(trimmed.to_string()));
        }
        // The canonical lowercase spelling keeps comparisons and partial file
        // names deterministic regardless of the case the release manifest used.
        Ok(Self(hex::encode(bytes)))
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const VALID: &str = "0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";

    #[test]
    fn test_accepts_uppercase_and_trims_whitespace() {
        let digest: Sha256Digest = format!("  {}  ", VALID.to_uppercase()).parse().unwrap();
        assert_eq!(digest.as_str(), VALID);
        assert_eq!(digest.prefix(16), "0123456789abcdef");
        assert!(digest.matches(&VALID.to_uppercase()));
        assert!(!digest.matches(&"f".repeat(64)));
    }

    #[test]
    fn test_rejects_empty_and_malformed_digests() {
        assert_eq!("".parse::<Sha256Digest>(), Err(DigestError::Empty));
        assert_eq!("  ".parse::<Sha256Digest>(), Err(DigestError::Empty));
        assert!(matches!(
            "deadbeef".parse::<Sha256Digest>(),
            Err(DigestError::Malformed(_))
        ));
        let non_hex = "g".repeat(64);
        assert!(matches!(
            non_hex.parse::<Sha256Digest>(),
            Err(DigestError::Malformed(_))
        ));
    }
}
