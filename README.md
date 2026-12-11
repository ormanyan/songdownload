# songdownload 🎵

Download songs from YouTube as high-quality audio. Put the links in a text file and run one command.

## Install (once)

```bash
cd download-song
./install.sh
```

This installs `yt-dlp`, `ffmpeg`, `deno` and the `songdownload` command into `~/.local/bin`. Re-run it any time to update.
To remove the command: `./install.sh --uninstall`.

## Use

1. Put YouTube links in a text file, one per line (see `links.txt`).
2. Run:

```bash
songdownload links.txt
```

The songs are saved to `~/Music/songdownload/` as **MP3 320 kbps** with cover art and tags.

| Command | What it does |
|---|---|
| `songdownload links.txt` | Download everything in the file |
| `songdownload` | Use `links.txt` / `songs.txt` from the current folder |
| `songdownload https://youtu.be/…` | Download a single link directly |
| `songdownload links.txt -o ~/Desktop/party` | Save to a different folder |
| `songdownload links.txt --best` | Keep YouTube's original audio (opus/m4a, no re-encode) |
| `songdownload links.txt --check` | Only show which links were found |
| `songdownload --update` | Update yt-dlp (fixes most "it stopped working" errors) |

## It's forgiving

- Extra spaces, tabs, blank lines, Windows/Mac line endings, a UTF-8/UTF-16 BOM
- Text around the link (`1. Artist - Song https://…`), quotes, `<…>`, trailing commas
- `youtu.be`, `music.youtube.com`, `m.youtube.com`, `shorts/`, `embed/`, links without `https://`, bare video IDs
- Tracking junk (`?si=`, `&t=`, `&list=`) is stripped, so one link means one song
- Duplicates are downloaded once
- A playlist link (`playlist?list=…`) downloads the whole playlist
- Re-running skips songs you already have. Ctrl+C stops cleanly, and running again picks up where it stopped.
- Failed links are saved to `failed_links.txt` in the music folder. Retry them with `songdownload ~/Music/songdownload/failed_links.txt`.
