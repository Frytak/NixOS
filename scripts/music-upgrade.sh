# List or replace kept YouTube discovery tracks (`* [yt].*`) in the music
# library so they can be upgraded manually to lossless files (e.g. from
# Monochrome) without leaving duplicates behind.
#
# Usage:
#   music-upgrade                           list kept YouTube tracks
#   music-upgrade replace YT_FILE NEW_FILE  move NEW_FILE into the library and
#                                           remove YT_FILE (paths may be
#                                           relative to $MUSIC_DIR or cwd)
set -euo pipefail

music_root="$(realpath "$MUSIC_DIR")"

usage() {
    cat >&2 <<'EOF'
Usage:
  music-upgrade
  music-upgrade replace <yt-file> <new-file>
EOF
    exit 2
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

    local dest_dir dest_file
    dest_dir="$(dirname "$yt_path")"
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
