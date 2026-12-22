"""Download a ListenBrainz recommendation playlist into the music library.

Fetches the newest playlist ListenBrainz generated for the token's user with
the configured source patch (e.g. "weekly-exploration"), downloads each track
from YouTube Music with yt-dlp, and replaces the previous batch in the
discovery directory. Tracks listed in the keep files are moved into the
library first, so they survive the swap.

Layout (paths come from the environment, set by modules/home/listenbrainz.nix):

    $MUSIC_DIR/$DISCOVER_SUBDIR/        current batch (synced by Syncthing)
    $MUSIC_DIR/$DISCOVER_SUBDIR/.keep-* filenames to keep, one per line,
                                        written by `music-keep` (one per host)
    $PLAYLIST_FILE                      MPD stored playlist for the batch
    $STATE_DIR/playlist                 MBID of the last downloaded playlist
    $STATE_DIR/previous/                the batch before the current one; a
                                        keep that syncs in late is still found

Nothing is wiped unless at least one new track was downloaded.

Usage: music-discover [--force]   (--force re-downloads an already seen playlist)
"""

import json
import os
import re
import shutil
import subprocess
import sys
import tempfile
import urllib.parse
import urllib.request
from pathlib import Path

import mutagen

API = "https://api.listenbrainz.org/1"
JSPF_PLAYLIST = "https://musicbrainz.org/doc/jspf#playlist"
# Android's shared storage rejects these in file names.
UNSAFE_CHARS = re.compile(r'[\\/:*?"<>|\x00-\x1f]')
# A recording longer than this is a mix or a full album upload, not a track.
MAX_DURATION_S = 15 * 60
AUDIO_SUFFIXES = {".opus", ".m4a", ".ogg", ".mp3", ".aac", ".flac"}
# Appended to filenames (not tags, so ListenBrainz scrobbles stay clean)
# to flag YouTube rips for manual lossless replacement via `music-upgrade`.
YT_MARKER = " [yt]"


def env_path(name: str) -> Path:
    return Path(os.environ[name]).expanduser()


def api_get(path: str, token: str) -> dict:
    request = urllib.request.Request(
        f"{API}{path}",
        headers={"Authorization": f"Token {token}", "User-Agent": "music-discover"},
    )
    with urllib.request.urlopen(request, timeout=60) as response:
        return json.load(response)


def newest_playlist(user: str, source_patch: str, token: str) -> dict | None:
    """Return the newest playlist of the given kind, without its tracks."""
    quoted = urllib.parse.quote(user)
    listing = api_get(f"/user/{quoted}/playlists/createdfor?count=100", token)
    candidates = []
    for entry in listing.get("playlists", []):
        playlist = entry["playlist"]
        meta = playlist.get("extension", {}).get(JSPF_PLAYLIST, {})
        algorithm = meta.get("additional_metadata", {}).get("algorithm_metadata", {})
        if algorithm.get("source_patch") == source_patch:
            candidates.append(playlist)
    return max(candidates, key=lambda p: p["date"], default=None)


def safe_name(text: str) -> str:
    return UNSAFE_CHARS.sub("_", text).strip(" .")[:150]


def download(track: dict, workdir: Path) -> Path | None:
    """Download the best YouTube Music match for a JSPF track into workdir."""
    artist, title = track["creator"], track["title"]
    match_filter = f"duration<={MAX_DURATION_S}"
    if track.get("duration"):
        # Accept the same recording with a different intro/outro length, but
        # not a live version, extended mix or music video with a skit.
        expected = track["duration"] / 1000
        slack = max(15, expected * 0.1)
        match_filter = f"duration>={expected - slack} & duration<={expected + slack}"

    query = f"{artist} {title}"
    sources = [
        # The "songs" tab returns official audio tracks, not music videos.
        "https://music.youtube.com/search?q=" + urllib.parse.quote_plus(query) + "#songs",
        f"ytsearch5:{artist} - {title}",
    ]
    for source in sources:
        subprocess.run(
            [
                "yt-dlp",
                "--quiet",
                "--no-warnings",
                "--playlist-items",
                "1:5",
                "--match-filter",
                match_filter,
                "--max-downloads",
                "1",
                "--format",
                "bestaudio",
                "--extract-audio",
                "--embed-metadata",
                "--embed-thumbnail",
                "--convert-thumbnails",
                "jpg",
                # Crop the 16:9 video thumbnail to the square cover in its middle.
                "--postprocessor-args",
                "ThumbnailsConvertor+FFmpeg_o:-vf crop=ih:ih",
                "--output",
                str(workdir / "%(id)s.%(ext)s"),
                source,
            ],
            check=False,
        )
        audio = [p for p in workdir.iterdir() if p.suffix in AUDIO_SUFFIXES]
        if audio:
            return audio[0]
    return None


def tag(path: Path, track: dict) -> None:
    """Overwrite YouTube's metadata with ListenBrainz's (MusicBrainz) data."""
    audio = mutagen.File(path, easy=True)
    if audio is None:
        return
    # YouTube's genre is always "Music" and its date is the upload date.
    for junk in ("genre", "date", "description", "synopsis", "comment", "purl"):
        if junk in audio:
            del audio[junk]
    audio["title"] = track["title"]
    audio["artist"] = track["creator"]
    if track.get("album"):
        audio["album"] = track["album"]
    identifiers = track.get("identifier") or []
    if isinstance(identifiers, str):
        identifiers = [identifiers]
    for identifier in identifiers:
        if "/recording/" in identifier:
            audio["musicbrainz_trackid"] = identifier.rsplit("/", 1)[-1]
    audio.save()


def read_keeps(discover_dir: Path) -> tuple[set[str], list[Path]]:
    names, files = set(), []
    for keep_file in discover_dir.glob(".keep-*"):
        files.append(keep_file)
        for line in keep_file.read_text().splitlines():
            if line.strip():
                names.add(Path(line.strip()).name)
    return names, files


def unique_destination(directory: Path, name: str) -> Path:
    destination = directory / name
    stem, suffix = destination.stem, destination.suffix
    counter = 1
    while destination.exists():
        destination = directory / f"{stem} ({counter}){suffix}"
        counter += 1
    return destination


def main() -> int:
    force = "--force" in sys.argv[1:]
    music_dir = env_path("MUSIC_DIR")
    subdir = os.environ["DISCOVER_SUBDIR"]
    discover_dir = music_dir / subdir
    playlist_file = env_path("PLAYLIST_FILE")
    state_dir = env_path("STATE_DIR")
    source_patch = os.environ["SOURCE_PATCH"]
    token = env_path("LISTENBRAINZ_TOKEN_FILE").read_text().strip()

    user = api_get("/validate-token", token).get("user_name")
    if not user:
        print("ListenBrainz rejected the token", file=sys.stderr)
        return 1

    playlist = newest_playlist(user, source_patch, token)
    if playlist is None:
        print(f"No '{source_patch}' playlist exists for {user} yet", file=sys.stderr)
        return 1
    mbid = playlist["identifier"].rsplit("/", 1)[-1]
    state_dir.mkdir(parents=True, exist_ok=True)
    seen_file = state_dir / "playlist"
    if not force and seen_file.exists() and seen_file.read_text().strip() == mbid:
        print(f"Already downloaded {playlist['title']}")
        return 0

    tracks = api_get(f"/playlist/{mbid}", token)["playlist"]["track"]
    print(f"Downloading {playlist['title']} ({len(tracks)} tracks)")

    staging = Path(tempfile.mkdtemp(prefix="music-discover-", dir=state_dir))
    downloaded: list[Path] = []
    try:
        for number, track in enumerate(tracks, 1):
            label = f"{track['creator']} - {track['title']}"
            with tempfile.TemporaryDirectory(dir=staging) as workdir:
                audio = download(track, Path(workdir))
                if audio is None:
                    print(f"[{number}/{len(tracks)}] not found: {label}")
                    continue
                tag(audio, track)
                destination = unique_destination(
                    staging, safe_name(label) + YT_MARKER + audio.suffix
                )
                audio.rename(destination)
                downloaded.append(destination)
                print(f"[{number}/{len(tracks)}] {label}")

        if not downloaded:
            print("Nothing downloaded, keeping the previous batch", file=sys.stderr)
            return 1

        # Keep what was marked, from this batch or the one before it.
        discover_dir.mkdir(parents=True, exist_ok=True)
        previous = state_dir / "previous"
        keep_names, keep_files = read_keeps(discover_dir)
        for name in keep_names:
            for candidate in (discover_dir / name, previous / name):
                if candidate.is_file():
                    kept = unique_destination(music_dir, name)
                    shutil.move(candidate, kept)
                    print(f"Kept {kept.name}")
                    break
        for keep_file in keep_files:
            keep_file.unlink()

        # Swap batches. The staging dir is in $STATE_DIR under $HOME, normally
        # the same filesystem as the library, so these moves are renames and
        # Syncthing never picks up a half-written file.
        shutil.rmtree(previous, ignore_errors=True)
        previous.mkdir()
        for old in discover_dir.iterdir():
            if old.is_file():
                shutil.move(old, previous / old.name)
        names = []
        for new in downloaded:
            shutil.move(new, discover_dir / new.name)
            names.append(new.name)

        playlist_file.parent.mkdir(parents=True, exist_ok=True)
        playlist_file.write_text("".join(f"{subdir}/{name}\n" for name in names))
        seen_file.write_text(mbid + "\n")
        print(f"Done: {len(names)}/{len(tracks)} tracks in {discover_dir}")
        return 0
    finally:
        shutil.rmtree(staging, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
