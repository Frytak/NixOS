# Toggle keeping discovery tracks by copying (hardlinking when on the same
# filesystem) them from $DISCOVER_SUBDIR into $KEEP_SUBDIR. Pressing once
# puts the track in $KEEP_SUBDIR; pressing again deletes it from $KEEP_SUBDIR.
#
# Usage: music-keep [FILE...]
# FILEs are paths relative to $MUSIC_DIR, as MPD reports them. Without
# arguments the current song is used: rmpc passes it in $CURRENT_SONG.
#
# Tracks are hardlinked/copied rather than moved because moving a file MPD is
# playing makes MPD's auto_update drop it from the queue and skip mid-song.
# The copy in $DISCOVER_SUBDIR disappears on the next `music-discover` swap.
set -euo pipefail

discover_dir="$MUSIC_DIR/$DISCOVER_SUBDIR"
keep_dir="$MUSIC_DIR/$KEEP_SUBDIR"

if [ "$#" -eq 0 ]; then
    if [ -z "${CURRENT_SONG:-}" ]; then
        echo "music-keep: no file given and nothing is playing" >&2
        exit 1
    fi
    set -- "$CURRENT_SONG"
fi

sync_keep_playlist() {
    mkdir -p "$(dirname "$KEEP_PLAYLIST_FILE")"
    local -a tracks=()
    if [ -d "$keep_dir" ]; then
        while IFS= read -r -d '' entry; do
            tracks+=("$KEEP_SUBDIR/$(basename "$entry")")
        done < <(find "$keep_dir" -maxdepth 1 -type f ! -name '.*' -print0 | sort -z)
    fi
    if [ "${#tracks[@]}" -eq 0 ]; then
        rm -f -- "$KEEP_PLAYLIST_FILE"
    else
        printf '%s\n' "${tracks[@]}" >"$KEEP_PLAYLIST_FILE"
    fi
}

for file in "$@"; do
    case "$file" in
        "$DISCOVER_SUBDIR"/*) ;;
        *)
            notify-send --app-name=music-keep "Not a discovery track" "$file"
            echo "music-keep: $file is not in $DISCOVER_SUBDIR/" >&2
            exit 1
            ;;
    esac

    name="${file#"$DISCOVER_SUBDIR"/}"
    src="$discover_dir/$name"
    dst="$keep_dir/$name"

    if [ -e "$dst" ]; then
        rm -- "$dst"
        notify-send --app-name=music-keep "Not keeping" "$name"
    else
        if [ ! -f "$src" ]; then
            notify-send --app-name=music-keep "Track not found" "$name"
            echo "music-keep: source file not found: $src" >&2
            exit 1
        fi
        mkdir -p "$keep_dir"
        # Hardlink on the same filesystem (instant, atomic for Syncthing, no
        # extra space); fall back to copy if $KEEP_SUBDIR is on another mount.
        if ! ln -- "$src" "$dst" 2>/dev/null; then
            cp -- "$src" "$dst"
        fi
        notify-send --app-name=music-keep "Keeping" "$name"
    fi
done

sync_keep_playlist
