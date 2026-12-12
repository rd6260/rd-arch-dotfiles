//! synced-lyrics: look up time-synced lyrics for one track.
//!
//!   synced-lyrics --artist A --title T [--album X] [--duration SECS]
//!
//! Checks the ~/.lrc cache first, then lrclib.net (caching hits). Prints one
//! JSON object on stdout:
//!
//!   {"artist":"A","title":"T","lines":[{"t":12340,"text":"…"}, …]}
//!
//! `lines` is empty when nothing was found. Player-agnostic: the shell reads
//! the track and playback position from MPRIS and does the syncing itself.

mod lrc;
mod lrclib;

use clap::Parser;
use serde::Serialize;
use std::path::PathBuf;
use std::process::ExitCode;

#[derive(Parser)]
struct Args {
    #[arg(long, default_value = "")]
    artist: String,
    #[arg(long)]
    title: String,
    #[arg(long, default_value = "")]
    album: String,
    /// Track length in seconds (0 = unknown)
    #[arg(long, default_value_t = 0.0)]
    duration: f64,
}

#[derive(Serialize)]
struct Line<'a> {
    t: u64,
    text: &'a str,
}

#[derive(Serialize)]
struct Output<'a> {
    artist: &'a str,
    title: &'a str,
    lines: Vec<Line<'a>>,
}

fn cache_path(artist: &str, title: &str) -> PathBuf {
    let mut path = PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".into()));
    path.push(".lrc");
    let _ = std::fs::create_dir_all(&path);
    path.push(format!(
        "{} - {}.lrc",
        artist.replace('/', "_"),
        title.replace('/', "_")
    ));
    path
}

fn main() -> ExitCode {
    let args = Args::parse();
    let artist = args.artist.trim();
    let title = args.title.trim();

    let path = cache_path(artist, title);
    let text = match std::fs::read_to_string(&path) {
        Ok(t) => Some(t),
        Err(_) => match lrclib::find_synced(artist, title, args.album.trim(), args.duration) {
            Ok(Some(t)) => {
                let _ = std::fs::write(&path, &t);
                Some(t)
            }
            Ok(None) => None,
            Err(e) => {
                eprintln!("synced-lyrics: lookup failed: {e}");
                return ExitCode::FAILURE;
            }
        },
    };

    let parsed = text.as_deref().map(lrc::parse).unwrap_or_default();
    let out = Output {
        artist: &args.artist,
        title: &args.title,
        lines: parsed
            .iter()
            .map(|l| Line { t: l.time_ms, text: &l.text })
            .collect(),
    };
    println!("{}", serde_json::to_string(&out).unwrap());
    ExitCode::SUCCESS
}
