#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
root=.build/checkouts/mlx-swift/Source/Cmlx/mlx-generated/metal
out=.build/shaders
mkdir -p "$out"
for f in "$root"/*.metal "$root"/steel/attn/kernels/*.metal; do
    obj="$out/$(basename "$f" .metal).air"
    xcrun -sdk macosx metal -std=metal3.1 -Wno-c++17-extensions -mmacosx-version-min=14.0 -I "$root" -c "$f" -o "$obj"
done
xcrun -sdk macosx metallib "$out"/*.air -o .build/mlx.metallib
