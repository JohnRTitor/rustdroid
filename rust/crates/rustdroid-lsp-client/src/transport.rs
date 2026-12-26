use {
    anyhow::{Result, anyhow},
    bytes::{Buf, BytesMut},
    tokio_util::codec::{Decoder, Encoder},
};

/// The separator between the header block and the body of an LSP frame.
const HEADER_SEPARATOR: &[u8] = b"\r\n\r\n";

/// The maximum size of the header block of a frame.
///
/// A hostile or broken peer must not grow the buffer without bound.
const MAX_HEADER_LEN: usize = 64 * 1024;

/// The maximum size of one LSP message (256 MiB).
const MAX_FRAME_LEN: usize = 256 * 1024 * 1024;

/// Encode a JSON-RPC 2.0 string into LSP-framed bytes (`Content-Length: <len>\r\n\r\n<payload>`).
#[must_use]
pub fn encode_lsp_message(payload: &str) -> Vec<u8> {
    let payload = payload.as_bytes();
    let header = format!("Content-Length: {}\r\n\r\n", payload.len());
    let mut framed = Vec::with_capacity(header.len() + payload.len());
    framed.extend_from_slice(header.as_bytes());
    framed.extend_from_slice(payload);
    framed
}

/// The `Content-Length` framing of the Language Server Protocol.
#[derive(Debug, Default)]
pub struct LspMessageCodec;

impl Decoder for LspMessageCodec {
    type Item = String;
    type Error = anyhow::Error;

    #[optimize(speed)]
    fn decode(&mut self, src: &mut BytesMut) -> Result<Option<Self::Item>> {
        let Some(header_end) = find_header_separator(src) else {
            if src.len() > MAX_HEADER_LEN {
                return Err(anyhow!("The LSP header exceeds {MAX_HEADER_LEN} bytes"));
            }
            return Ok(None);
        };
        if header_end > MAX_HEADER_LEN {
            return Err(anyhow!("The LSP header exceeds {MAX_HEADER_LEN} bytes"));
        }

        let header = std::str::from_utf8(&src[..header_end])
            .map_err(|error| anyhow!("Invalid UTF-8 in LSP header: {error}"))?;

        // The header names are case-insensitive and other headers may be
        // interleaved: every line is inspected and the last Content-Length wins.
        let mut content_length: Option<usize> = None;
        for line in header.split("\r\n") {
            let Some((name, value)) = line.split_once(':') else {
                continue;
            };
            if name.trim().eq_ignore_ascii_case("content-length") {
                content_length = Some(
                    value
                        .trim()
                        .parse::<usize>()
                        .map_err(|error| anyhow!("Invalid Content-Length '{value}': {error}"))?,
                );
            }
        }

        let Some(length) = content_length else {
            return Err(anyhow!("Missing Content-Length in header: {header}"));
        };
        if length > MAX_FRAME_LEN {
            return Err(anyhow!(
                "The Content-Length {length} exceeds the maximum of {MAX_FRAME_LEN} bytes"
            ));
        }

        let body_start = header_end + HEADER_SEPARATOR.len();
        // A hostile length header must neither overflow nor panic.
        let Some(body_end) = body_start.checked_add(length) else {
            return Err(anyhow!(
                "The Content-Length {length} does not fit into a message"
            ));
        };

        // Check if full payload has arrived
        if src.len() < body_end {
            return Ok(None);
        }

        let mut frame = src.split_to(body_end);
        frame.advance(body_start);
        // The body is a JSON-RPC message: the protocol requires UTF-8.
        String::from_utf8(frame.to_vec())
            .map(Some)
            .map_err(|error| anyhow!("Invalid UTF-8 in LSP body: {error}"))
    }
}

impl Encoder<String> for LspMessageCodec {
    type Error = anyhow::Error;

    fn encode(&mut self, item: String, dst: &mut BytesMut) -> Result<()> {
        let payload = item.as_bytes();
        dst.reserve(payload.len() + 32);
        dst.extend_from_slice(format!("Content-Length: {}\r\n\r\n", payload.len()).as_bytes());
        dst.extend_from_slice(payload);
        Ok(())
    }
}

/// The position of the header separator in [bytes].
#[optimize(speed)]
fn find_header_separator(bytes: &[u8]) -> Option<usize> {
    bytes
        .windows(HEADER_SEPARATOR.len())
        .position(|window| window == HEADER_SEPARATOR)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_encode_and_decode_message() {
        let payload = r#"{"jsonrpc":"2.0","method":"initialized"}"#;
        let framed = encode_lsp_message(payload);

        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(&framed[..]);

        let msg = codec.decode(&mut buffer).expect("Failed to decode message");
        assert_eq!(msg, Some(payload.to_string()));
        assert_eq!(codec.decode(&mut buffer).unwrap(), None);
        assert!(buffer.is_empty());
    }

    #[test]
    fn test_chunked_streaming_decode() {
        let payload = r#"{"jsonrpc":"2.0","id":1,"result":true}"#;
        let framed = encode_lsp_message(payload);

        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::new();
        // Push half of the message
        let split_at = framed.len() / 2;
        buffer.extend_from_slice(&framed[..split_at]);
        assert_eq!(codec.decode(&mut buffer).unwrap(), None);

        // Push remainder
        buffer.extend_from_slice(&framed[split_at..]);
        let msg = codec.decode(&mut buffer).expect("Failed to decode message");
        assert_eq!(msg, Some(payload.to_string()));
    }

    #[test]
    fn test_a_lowercase_header_and_extra_headers_are_accepted() {
        let payload = r#"{"jsonrpc":"2.0","id":2,"result":null}"#;
        let framed = format!(
            "content-length: {}\r\nContent-Type: application/vscode-jsonrpc; charset=utf-8\r\n\r\n{payload}",
            payload.len()
        );

        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(framed.as_bytes());

        assert_eq!(
            codec.decode(&mut buffer).expect("the message is decoded"),
            Some(payload.to_string())
        );
    }

    #[test]
    fn test_a_huge_content_length_is_an_error_not_a_panic() {
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(&b"Content-Length: 18446744073709551615\r\n\r\n"[..]);

        let error = codec
            .decode(&mut buffer)
            .expect_err("an impossible length must be refused");
        assert!(error.to_string().contains("Content-Length"));
    }

    #[test]
    fn test_the_last_content_length_wins() {
        let payload = "{}";
        // The first header is too short, the last one is right: the last one
        // wins, like in the LSP framing.
        let framed = format!(
            "Content-Length: 1\r\nContent-Length: {}\r\n\r\n{payload}",
            payload.len()
        );

        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(framed.as_bytes());

        assert_eq!(
            codec.decode(&mut buffer).unwrap(),
            Some(payload.to_string())
        );
    }

    #[test]
    fn test_a_frame_larger_than_the_limit_is_an_error() {
        let mut codec = LspMessageCodec;
        let mut buffer =
            BytesMut::from(format!("Content-Length: {}\r\n\r\n", MAX_FRAME_LEN + 1).as_bytes());

        let error = codec
            .decode(&mut buffer)
            .expect_err("an oversized frame must be refused");
        assert!(error.to_string().contains("maximum"), "{error}");
    }

    #[test]
    fn test_an_endless_header_is_an_error() {
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(&vec![b'a'; MAX_HEADER_LEN + 1][..]);

        let error = codec
            .decode(&mut buffer)
            .expect_err("an endless header must be refused");
        assert!(error.to_string().contains("header"), "{error}");
    }

    #[test]
    fn test_the_encoder_writes_the_frame() {
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::new();

        codec
            .encode("{\"id\":1}".to_string(), &mut buffer)
            .expect("the frame is written");

        assert_eq!(buffer.to_vec(), encode_lsp_message("{\"id\":1}"));
    }

    #[test]
    fn test_a_missing_content_length_is_an_error() {
        let mut codec = LspMessageCodec;
        let mut buffer = BytesMut::from(&b"Content-Type: application/json\r\n\r\n{}"[..]);

        assert!(codec.decode(&mut buffer).is_err());
    }
}
