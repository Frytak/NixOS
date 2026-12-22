# Music

Local music library (`~/Music`) played through MPD + `rmpc`, synced across `bbm`,
`pavilion` and `oppo-a98-5g` with Syncthing over Tailscale, scrobbled to
ListenBrainz, and fed weekly recommendations with a manual lossless upgrade
workflow.

## Usage

### Listening and playlists (`rmpc`)

Open `rmpc` to browse and play `~/Music`. Plays are scrobbled to ListenBrainz
automatically by `listenbrainz-mpd`.

- `1`–`5`: switch tabs (`Queue`, `Albums`, `Playlists`, `Artists`, `Search`)
- `3` (`Playlists`): contains your stored playlists, including **`Discover`**
  (the current weekly recommendation batch) and **`Keep`** (tracks you saved
  from `Discover`)
- `F`: toggle keeping the currently playing `Discover` track

### Weekly discovery (`music-discover`)

BBM pulls your ListenBrainz `weekly-exploration` playlist automatically every
Monday at `12:00` (`music-discover.timer`). You can also trigger it by hand on
BBM:

```sh
music-discover          # download if ListenBrainz generated a newer playlist
music-discover --force  # re-download the current playlist even if already seen
```

Tracks are downloaded from YouTube Music with ` [yt]` appended to their
filenames (e.g. `Artist - Title [yt].opus`) and placed in `~/Music/Discover/`
alongside `~/Music/.playlists/Discover.m3u`. On each new pull, `Discover/` is
replaced with the new batch.

### Keeping and unkeeping tracks (`music-keep`)

While playing a track from `Discover` in `rmpc`:

- **Press `F` once** to keep it: the track is placed into `~/Music/Keep/`, added
  to the `Keep` playlist, and a `Keeping` notification appears. Playback is not
  interrupted.
- **Press `F` a second time** on that track to unkeep it: it is deleted from
  `~/Music/Keep/`, removed from the `Keep` playlist, and a `Not keeping`
  notification appears.

You can also invoke it from the shell with paths relative to `~/Music`:

```sh
music-keep "Discover/Artist - Title [yt].opus"
```

On the phone, copy or move a file from `Discover/` into `Keep/` (or directly
into `~/Music/`) using any file manager; Syncthing syncs the change back to both
machines.

### Upgrading kept tracks to FLAC (`music-upgrade`)

Kept YouTube rips stay in `~/Music/Keep/` so they do not mix into the main
library until you replace them with lossless files (e.g. downloaded manually
from `monochrome.st`):

```sh
# List kept [yt] tracks with clean Artist - Title lines to search for
music-upgrade

# Move a downloaded FLAC into ~/Music/ and remove the [yt] rip from Keep/
music-upgrade replace "Artist - Title [yt].opus" ~/Downloads/"Artist - Title.flac"
```

`music-upgrade` works on both BBM and Pavilion. For tracks in `~/Music/Keep/`,
`replace` graduates the lossless file straight into `~/Music/`, removes the
`[yt]` copy from `Keep/`, and updates `Keep.m3u`. For `[yt]` files elsewhere in
`~/Music/`, it replaces them in place.

### Checking Syncthing

Syncthing runs in the background and syncs `~/Music` whenever devices are on
the tailnet. Status is shown in the Noctalia bar widget. To open the Syncthing
web UI locally (it binds to a Unix socket rather than TCP):

```sh
socat TCP-LISTEN:8384,bind=127.0.0.1 UNIX-CONNECT:~/.local/state/syncthing/gui.sock
```

---

## How it works

### Directory layout

```text
~/Music/
  <Artist - Title>.flac       main library (synced)
  Discover/                   current weekly recommendation batch (synced, replaced each pull)
  Keep/                       kept discovery tracks awaiting FLAC upgrade (synced, untouched by pulls)
  .playlists/                 MPD stored playlists: Discover.m3u, Keep.m3u, user playlists (synced)
  .mpd/                       per-host MPD database, queue state, Unix socket (NOT synced)
  .stversions/                Syncthing 14-day trashcan for deleted/replaced files (per-host)

~/.local/state/music-discover/
  playlist                    MusicBrainz playlist MBID of the last downloaded batch
  music-discover-*/           temporary staging directory during downloads (removed on exit)
```

Dot-prefixed folders like `.playlists` stay hidden from MPD's library scan and
Android media scanners while still syncing through Syncthing. `/.mpd` is listed
in Syncthing's `ignorePatterns` (`users/frytak/default.nix`) because each host
keeps its own MPD socket, queue and database.

### Module wiring

| Component | Where it's configured | Active on |
| --- | --- | --- |
| MPD, `mpd-mpris`, `rmpc` | `modules/home/rmpc/` (enabled in `users/frytak/default.nix`) | BBM, Pavilion |
| `listenbrainz-mpd`, `music-keep`, `music-upgrade`, `music-discover` | `modules/home/listenbrainz.nix` (enabled in `users/frytak/default.nix`) | BBM, Pavilion |
| `music-discover.timer` / `.service` | `modules.home.listenbrainz.discovery.download = true` in `hosts/BBM/home.nix` | BBM only |
| Syncthing | `modules/home/syncthing.nix` (devices & `music` folder in `users/frytak/default.nix`) | BBM, Pavilion (+ phone) |

Only BBM runs the download timer so two hosts never fight over replacing the
synced `Discover/` folder. `music-discover`, `music-keep` and `music-upgrade`
are wrapped in `modules/home/listenbrainz.nix` with a shared `layout` env set
(`MUSIC_DIR`, `DISCOVER_SUBDIR`, `KEEP_SUBDIR`) and playlist paths so all three
always agree on directories.

### `music-discover` (`scripts/music-discover.py`)

1. Reads the ListenBrainz token from `config.sops.secrets."listenbrainz/token"`
   and validates it via `GET /1/validate-token`.
2. Queries `/1/user/<user>/playlists/createdfor` for the newest playlist whose
   JSPF `source_patch` matches `discovery.source` (`weekly-exploration`). If its
   MBID matches `~/.local/state/music-discover/playlist` (and `--force` was not
   passed), it exits `0` without touching anything.
3. For each track, runs `yt-dlp` against YouTube Music's `#songs` tab first,
   then falls back to `ytsearch5:`. A `--match-filter` bounds duration to ±10%
   (minimum ±15s) of MusicBrainz's duration, or `<= 15m` when unknown, to skip
   full-album uploads, live versions and skits. Cover art is cropped to a square
   with ffmpeg and embedded.
4. Overwrites YouTube's noisy metadata (`genre`, upload `date`, `description`,
   etc.) via `mutagen` with MusicBrainz `title`, `artist`, `album` and
   `musicbrainz_trackid`. The ` [yt]` marker is put **only in the filename**,
   never in the tags, so `listenbrainz-mpd` scrobbles stay accurate.
5. Downloads into a temp staging dir under `~/.local/state/music-discover/`
   (same filesystem as `~/Music`). If at least one track succeeded, old files in
   `Discover/` are unlinked, staged files are moved into `Discover/` via atomic
   renames (so Syncthing never picks up half-written files), `Discover.m3u` is
   rewritten, and the playlist MBID is recorded.
6. The systemd unit (`music-discover.service`) runs at `Nice=10` and retries
   every 15 minutes (up to 8 times per day) on failure—covering offline resume
   or a playlist not yet generated.

### `music-keep` (`scripts/music-keep.sh`)

- Bound to `F` in `rmpc` via `modules.home.rmpc.extraGlobalKeybinds`; `rmpc`
  passes the playing track path (relative to `~/Music`) in `$CURRENT_SONG`.
- Rejects tracks outside `Discover/`.
- **Why hardlink/copy instead of `mv`:** MPD runs with `auto_update "yes"`. If
  the playing file disappears from `Discover/`, MPD drops it from the queue and
  skips mid-song. Hardlinking (`ln`, falling back to `cp` across filesystems)
  into `Keep/` is instant, atomic for Syncthing, uses no extra disk space on the
  same filesystem, and leaves the playing `Discover/` entry intact until next
  week's swap removes it.
- Pressing `F` again sees the file already in `Keep/`, deletes it from `Keep/`,
  and regenerates `Keep.m3u` (deleting `Keep.m3u` when `Keep/` becomes empty).

### `music-upgrade` (`scripts/music-upgrade.sh`)

- Listing scans `~/Music` recursively for `*\[yt\]*`, pruning `Discover/` and
  dot-directories (`.mpd`, `.playlists`, `.stversions`), and strips the
  extension, duplicate counter, and ` [yt]` suffix to print copy-pasteable search
  queries.
- `replace` resolves the target inside `Keep/` first, then `~/Music/`, then as a
  literal path. Before touching anything it verifies via `realpath` that the
  file to remove is inside `~/Music`, contains `[yt]` in its basename, and that
  the destination does not already exist. If the `[yt]` file came from `Keep/`,
  the replacement is moved to `~/Music/` and `Keep.m3u` is regenerated.

### Syncthing and secrets

- Configured in `modules/home/syncthing.nix` with global discovery, local
  discovery, relays and NAT traversal all disabled. Peers dial each other by
  Tailscale MagicDNS name on port `22000` (not opened in the firewall; reachable
  only over trusted `tailscale0`). See [security.md](security.md).
- Secrets live in `secrets/secrets.yaml` ([secrets.md](secrets.md)):
  - `listenbrainz/token` — scrobbling + recommendation pulls
  - `syncthing/<host>/cert`, `syncthing/<host>/key` — stable Syncthing device
    IDs across reinstalls
