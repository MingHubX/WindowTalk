#!/bin/bash
# Print deterministic third-party notices for this checkout. Run from the project root.
set -euo pipefail
export LC_ALL=C
cd Engine/.build/checkouts
emit() {
    [[ -s "$1" ]] || { echo "Missing notice: $1" >&2; exit 1; }
    printf '\n\n======== %s ========\n\n' "$1"
    cat "$1"
}
echo "WindowTalk OSS | Third-party software"
echo "Versions and revisions are recorded in Engine/Package.resolved."
echo "Zstandard is used under its BSD license."
for src in EventSource mlx-audio-swift mlx-swift swift-asn1 swift-collections swift-crypto swift-huggingface swift-jinja swift-numerics swift-transformers yyjson zstd; do
    found=0
    for file in "$src"/LICENSE* "$src"/NOTICE*; do
        if [[ -f "$file" ]]; then emit "$file"; found=1; fi
    done
    [[ "$found" = 1 ]] || { echo "Missing license for $src" >&2; exit 1; }
done
base=mlx-swift/Source/Cmlx
for file in mlx-swift/ACKNOWLEDGMENTS.md "$base"/{mlx,mlx-c}/{LICENSE,ACKNOWLEDGMENTS.md} \
    "$base"/{fmt/LICENSE,json/LICENSE.MIT,metal-cpp/LICENSE.txt,vendor-README.md}; do
    emit "$file"
done
printf '\n\n======== PocketFFT | header shipped with the pinned MLX version ========\n\n'
sed -n '1,/^\*\//p' "$base/mlx/mlx/3rdparty/pocketfft.h"
printf '\n======== Additional notices in nlohmann/json 3.11.3 ========\n\n'
grep -E 'SPDX-FileCopyrightText:|Copyright \(c\) ' "$base/json/single_include/nlohmann/json.hpp" | sort -u
printf '\n======== Additional MLX Audio source attributions ========\n\n'
find mlx-audio-swift/Sources/{MLXAudioTTS,MLXAudioCodecs,MLXAudioCore,MLXAudioG2P} -name '*.swift' -exec grep -h '^// Copyright' {} + | sort -u
