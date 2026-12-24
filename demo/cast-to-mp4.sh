#!/usr/bin/env bash
# Turns a short asciinema recording into an MP4 for the blog post.
#
#   demo/cast-to-mp4.sh IN.cast OUT.mp4 [AGG_OPTION...]
#
# Extra options go to agg, for example --cols 96 --rows 31 for a 4:3 video (Claude Code draws on 88 columns).
#
# Needs agg (cargo install --locked --git https://github.com/asciinema/agg) and ffmpeg.
set -euo pipefail

in="$1"
out="$2"
shift 2
tmp="$(mktemp -d)"
trap 'rm -rf "${tmp}"' EXIT

# agg draws a no-break space as a missing glyph: Claude Code prints some after its prompt and arrows.
sed 's/\xc2\xa0/ /g' "${in}" > "${tmp}/in.cast"

# The idle limit stays above the pauses that trim-cast.py adds, and the last frame stays long enough to read.
agg --text-font-family "DejaVu Sans Mono,FreeMono,Noto Sans Symbols2,Noto Sans Symbols" \
    --font-size 14 --fps-cap 15 --idle-time-limit 5 --last-frame-duration 4 "$@" \
    "${tmp}/in.cast" "${tmp}/out.gif" > /dev/null

ffmpeg -loglevel error -y -i "${tmp}/out.gif" \
    -vf "fps=15,scale=trunc(iw/2)*2:trunc(ih/2)*2" -pix_fmt yuv420p \
    -c:v libx264 -crf 23 -preset slow -movflags +faststart "${out}"
echo "${out}: $(du -h "${out}" | cut -f1)"
