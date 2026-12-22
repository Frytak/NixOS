# Mark discovery tracks to be kept in the library when the next batch is
# pulled (see scripts/music-discover.py).
#
# Usage: music-keep [FILE...]
# FILEs are paths relative to $MUSIC_DIR, as MPD reports them. Without
# arguments the current song is used: rmpc passes it in $CURRENT_SONG.
#
# Tracks are only marked, not moved: moving a file MPD is playing makes MPD
# drop it from the queue and skip to the next song. To keep a track right
# away (e.g. from the phone), move it out of the discovery folder instead.
set -euo pipefail

keep_file="$MUSIC_DIR/$DISCOVER_SUBDIR/.keep-$KEEP_HOST"

if [ "$#" -eq 0 ]; then
    if [ -z "${CURRENT_SONG:-}" ]; then
        echo "music-keep: no file given and nothing is playing" >&2
        exit 1
    fi
    set -- "$CURRENT_SONG"
fi

for file in "$@"; do
    case "$file" in
        "$DISCOVER_SUBDIR"/*) ;;
        *)
            notify-send --app-name=music-keep "Not a discovery track" "$file"
            echo "music-keep: $file is not in $DISCOVER_SUBDIR/" >&2
            exit 1
            ;;
    esac
    if ! grep -qxF -- "$file" "$keep_file" 2>/dev/null; then
        printf '%s\n' "$file" >>"$keep_file"
    fi
    notify-send --app-name=music-keep "Keeping" "${file#"$DISCOVER_SUBDIR"/}"
done
