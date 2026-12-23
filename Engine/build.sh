#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release --product VoiceEngine -j "${JOBS:-6}" --disable-automatic-resolution \
    -Xcc "-ffile-prefix-map=$PWD=/src/Engine" \
    -Xcxx "-ffile-prefix-map=$PWD=/src/Engine" \
    -Xswiftc -file-prefix-map -Xswiftc "$PWD=/src/Engine" \
    -Xswiftc -debug-prefix-map -Xswiftc "$PWD=/src/Engine"
if [[ ! -f .build/mlx.metallib || Package.resolved -nt .build/mlx.metallib || metal.sh -nt .build/mlx.metallib ]]; then
    ./metal.sh
fi
cp .build/mlx.metallib .build/release/mlx.metallib
