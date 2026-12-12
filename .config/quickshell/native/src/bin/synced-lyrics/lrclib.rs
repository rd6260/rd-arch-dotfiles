//! Minimal lrclib.net client: exact lookup first, then progressively looser
//! searches so players with messy metadata (browsers, YouTube) still match.

use std::error::Error;
use std::io::{Read, Write};
use std::net::TcpStream;
use std::sync::Arc;

type Res<T> = Result<T, Box<dyn Error>>;

/// Search hits further than this from the track length are a different cut.
const MAX_DURATION_DIFF: f64 = 15.0;

fn url_encode(s: &str) -> String {
    let mut out = String::new();
    for byte in s.bytes() {
        match byte {
            b'A'..=b'Z' | b'a'..=b'z' | b'0'..=b'9' | b'-' | b'_' | b'.' | b'~' => {
                out.push(byte as char);
            }
            _ => out.push_str(&format!("%{:02X}", byte)),
        }
    }
    out
}

fn decode_chunked(body: &[u8]) -> Vec<u8> {
    let mut decoded = Vec::new();
    let mut pos = 0;
    while pos < body.len() {
        let Some(rel) = body[pos..].windows(2).position(|w| w == b"\r\n") else {
            break;
        };
        let end = pos + rel;
        let hex_str = std::str::from_utf8(&body[pos..end]).unwrap_or("");
        let hex_str = hex_str.split(';').next().unwrap_or("").trim();
        let size = usize::from_str_radix(hex_str, 16).unwrap_or(0);
        if size == 0 {
            break;
        }
        pos = end + 2;
        if pos + size > body.len() {
            break;
        }
        decoded.extend_from_slice(&body[pos..pos + size]);
        pos += size + 2; // chunk data is followed by \r\n
    }
    decoded
}

/// GET https://lrclib.net{path} → (status, body)
fn http_get(path: &str) -> Res<(u16, Vec<u8>)> {
    let mut root_store = rustls::RootCertStore::empty();
    root_store.extend(webpki_roots::TLS_SERVER_ROOTS.iter().cloned());
    let config = Arc::new(
        rustls::ClientConfig::builder()
            .with_root_certificates(root_store)
            .with_no_client_auth(),
    );

    let conn = rustls::ClientConnection::new(config, "lrclib.net".try_into()?)?;
    let sock = TcpStream::connect("lrclib.net:443")?;
    sock.set_read_timeout(Some(std::time::Duration::from_secs(15)))?;
    let mut stream = rustls::StreamOwned::new(conn, sock);

    let request = format!(
        "GET {} HTTP/1.1\r\n\
         Host: lrclib.net\r\n\
         User-Agent: synced-lyrics/0.2.0\r\n\
         Accept: application/json\r\n\
         Connection: close\r\n\
         \r\n",
        path
    );
    stream.write_all(request.as_bytes())?;

    let mut response = Vec::new();
    // lrclib may close without close_notify; keep whatever arrived.
    if let Err(e) = stream.read_to_end(&mut response) {
        if response.is_empty() {
            return Err(e.into());
        }
    }

    let header_end = response
        .windows(4)
        .position(|w| w == b"\r\n\r\n")
        .ok_or("Invalid HTTP response")?;
    let headers = std::str::from_utf8(&response[..header_end])?;
    let status: u16 = headers
        .split_whitespace()
        .nth(1)
        .and_then(|s| s.parse().ok())
        .ok_or("Invalid HTTP status line")?;

    let body_raw = &response[header_end + 4..];
    let body = if headers.to_ascii_lowercase().contains("transfer-encoding: chunked") {
        decode_chunked(body_raw)
    } else {
        body_raw.to_vec()
    };
    Ok((status, body))
}

fn synced_of(v: &serde_json::Value) -> Option<String> {
    v.get("syncedLyrics")
        .and_then(|s| s.as_str())
        .filter(|s| !s.trim().is_empty())
        .map(str::to_string)
}

/// Exact match: needs all four fields (lrclib rejects the request otherwise).
fn get_exact(artist: &str, title: &str, album: &str, duration: f64) -> Res<Option<String>> {
    let path = format!(
        "/api/get?artist_name={}&track_name={}&album_name={}&duration={}",
        url_encode(artist),
        url_encode(title),
        url_encode(album),
        duration.round() as u64
    );
    let (status, body) = http_get(&path)?;
    if status != 200 {
        return Ok(None);
    }
    Ok(synced_of(&serde_json::from_slice(&body)?))
}

/// Search, then keep the synced hit whose length is closest to ours.
fn search(query: &str, duration: f64) -> Res<Option<String>> {
    let (status, body) = http_get(&format!("/api/search?{}", query))?;
    if status != 200 {
        return Ok(None);
    }
    let hits: Vec<serde_json::Value> = serde_json::from_slice(&body)?;
    let mut best: Option<(f64, String)> = None;
    for hit in &hits {
        let Some(synced) = synced_of(hit) else { continue };
        let diff = match hit.get("duration").and_then(|d| d.as_f64()) {
            Some(d) if duration > 0.0 => (d - duration).abs(),
            _ => 0.0,
        };
        if duration > 0.0 && diff > MAX_DURATION_DIFF {
            continue;
        }
        if best.as_ref().is_none_or(|(b, _)| diff < *b) {
            best = Some((diff, synced));
        }
    }
    Ok(best.map(|(_, s)| s))
}

/// Strip the usual video-title noise: "(Official Video)", "[Lyrics]", "ft. X" …
fn clean_title(s: &str) -> String {
    let mut out = String::new();
    let mut depth = 0;
    for c in s.chars() {
        match c {
            '(' | '[' | '【' => depth += 1,
            ')' | ']' | '】' => depth = (depth - 1).max(0),
            _ if depth == 0 => out.push(c),
            _ => {}
        }
    }
    let lower = out.to_ascii_lowercase(); // same byte offsets as `out`
    let cut = [" ft. ", " feat. ", " ft ", " feat ", " | "]
        .iter()
        .filter_map(|p| lower.find(p))
        .min()
        .unwrap_or(out.len());
    out[..cut].trim().trim_matches(|c| c == '-' || c == '"').trim().to_string()
}

fn clean_artist(s: &str) -> String {
    let s = s.trim();
    let s = s.strip_suffix(" - Topic").unwrap_or(s);
    let s = s.strip_suffix("VEVO").unwrap_or(s);
    s.trim().to_string()
}

pub fn find_synced(artist: &str, title: &str, album: &str, duration: f64) -> Res<Option<String>> {
    if !artist.is_empty() && !album.is_empty() && duration > 0.0 {
        if let Some(s) = get_exact(artist, title, album, duration)? {
            return Ok(Some(s));
        }
    }

    // Candidate (artist, title) pairs, most trustworthy first.
    let mut pairs: Vec<(String, String)> = Vec::new();
    let ct = clean_title(title);
    let ca = clean_artist(artist);
    pairs.push((artist.to_string(), title.to_string()));
    pairs.push((ca.clone(), ct.clone()));
    // "Artist - Title" crammed into the title (common for videos)
    if let Some((a, t)) = ct.split_once(" - ") {
        pairs.push((a.trim().to_string(), clean_title(t)));
    }
    pairs.dedup();

    for (a, t) in &pairs {
        if t.is_empty() {
            continue;
        }
        let q = if a.is_empty() {
            format!("track_name={}", url_encode(t))
        } else {
            format!("track_name={}&artist_name={}", url_encode(t), url_encode(a))
        };
        if let Some(s) = search(&q, duration)? {
            return Ok(Some(s));
        }
    }

    // Last resort: free-text search.
    let free = format!("{} {}", ca, ct);
    let free = free.trim();
    if !free.is_empty() {
        return search(&format!("q={}", url_encode(free)), duration);
    }
    Ok(None)
}
