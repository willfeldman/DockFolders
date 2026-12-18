#!/bin/bash
# Renders the showcase video to docs/demo.mp4 and docs/demo.webp. Needs ffmpeg.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build docs
FPS="${FPS:-60}"
# The film is drawn with the app's own icon renderer and sizes.
swiftc -O -o build/demo Demo/main.swift Sources/DockFolders/IconRenderer.swift \
    Sources/DockFolders/Model.swift Sources/DockFolders/Metrics.swift
FPS="$FPS" build/demo | ffmpeg -loglevel error -y -f rawvideo -pix_fmt bgra -s 1920x1080 -r "$FPS" -i - \
    -c:v libx264 -preset slow -crf 17 -pix_fmt yuv420p -movflags +faststart docs/demo.mp4
# The README's looping clip: animated WebP keeps the soft gradients that a GIF would band.
ffmpeg -loglevel error -y -t 15.5 -i docs/demo.mp4 -vf "fps=30,scale=960:-1:flags=lanczos" \
    -c:v libwebp_anim -lossless 0 -q:v 80 -compression_level 4 -loop 0 docs/demo.webp
ls -lh docs/demo.mp4 docs/demo.webp
