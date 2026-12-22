# List or replace kept YouTube discovery tracks (`* [yt].*`) so they can be
# upgraded manually to lossless files (e.g. from Monochrome) without leaving
# duplicates behind.
#
# Replacing a track from $KEEP_SUBDIR moves the lossless file into the main
# $MUSIC_DIR library and removes the YouTube rip from $KEEP_SUBDIR.
#
# Usage:
#   music-upgrade                           list kept YouTube tracks
#   music-upgrade replace YT_FILE NEW_FILE  upgrade YT_FILE with NEW_FILE
#                                           (YT_FILE may be a name in $KEEP_SUBDIR,
#                                           a path relative to $MUSIC_DIR, or a path)
set -euo pipefail

music_root="$(realpath "$MUSIC_DIR")"
keep_dir="$music_root/$KEEP_SUBDIR"

usage() {
    cat >&2 <<'EOF'
Usage:
  music-upgrade
  music-upgrade replace <yt-file> <new-file>
EOF
    exit 2
}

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

list_tracks() {
    local -a tracks=()
    while IFS= read -r -d '' file; do
        tracks+=("${file#"$music_root"/}")
    done < <(
        find "$music_root" \
            \( -path "$music_root/$DISCOVER_SUBDIR" -o -path "$music_root/.*" \) -prune \
            -o -type f -name '*\[yt\]*' -print0 \
        | sort -z
    )

    if [ "${#tracks[@]}" -eq 0 ]; then
        echo "No kept YouTube tracks in $MUSIC_DIR."
        return 0
    fi

    echo "Kept YouTube tracks to upgrade (${#tracks[@]}):"
    local rel base query
    for rel in "${tracks[@]}"; do
        base="$(basename "$rel")"
        # Strip extension and the ` [yt]` marker (plus any duplicate counter)
        # so the line can be copied straight into Monochrome search.
        query="${base%.*}"
        query="${query% \([0-9]*\)}"
        query="${query% \[yt\]}"
        printf '  %s\n    file: %s\n' "$query" "$rel"
    done
}

replace_track() {
    if [ "$#" -ne 2 ]; then
        usage
    fi

    local yt_arg="$1"
    local new_arg="$2"
    local yt_path new_path

    if [ -f "$yt_arg" ]; then
        yt_path="$(realpath "$yt_arg")"
    elif [ -f "$keep_dir/$yt_arg" ]; then
        yt_path="$(realpath "$keep_dir/$yt_arg")"
    elif [ -f "$music_root/$yt_arg" ]; then
        yt_path="$(realpath "$music_root/$yt_arg")"
    else
        echo "music-upgrade: YouTube track not found: $yt_arg" >&2
        exit 1
    fi

    case "$yt_path" in
        "$music_root"/*) ;;
        *)
            echo "music-upgrade: refusing to remove file outside $MUSIC_DIR: $yt_path" >&2
            exit 1
            ;;
    esac

    case "$(basename "$yt_path")" in
        *"[yt]"*) ;;
        *)
            echo "music-upgrade: refusing to remove file without [yt] marker: $yt_path" >&2
            exit 1
            ;;
    esac

    if [ ! -f "$new_arg" ]; then
        echo "music-upgrade: replacement file not found: $new_arg" >&2
        exit 1
    fi
    new_path="$(realpath "$new_arg")"

    local dest_dir dest_file from_keep=0
    case "$yt_path" in
        "$keep_dir"/*)
            # Graduate upgraded tracks out of Keep/ into the main library.
            dest_dir="$music_root"
            from_keep=1
            ;;
        *)
            dest_dir="$(dirname "$yt_path")"
            ;;
    esac
    dest_file="$dest_dir/$(basename "$new_path")"

    if [ "$new_path" = "$yt_path" ]; then
        echo "music-upgrade: source and replacement are the same file" >&2
        exit 1
    fi
    if [ -e "$dest_file" ] && [ "$dest_file" != "$new_path" ]; then
        echo "music-upgrade: destination already exists: $dest_file" >&2
        exit 1
    fi

    if [ "$dest_file" != "$new_path" ]; then
        mv -- "$new_path" "$dest_file"
    fi
    rm -- "$yt_path"
    if [ "$from_keep" -eq 1 ]; then
        sync_keep_playlist
    fi
    echo "Upgraded: ${yt_path#"$music_root"/} -> ${dest_file#"$music_root"/}"
}

case "${1:-}" in
    "")
        list_tracks
        ;;
    replace)
        shift
        replace_track "$@"
        ;;
    -h | --help)
        usage
        ;;
    *)
        usage
        ;;
esac
