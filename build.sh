#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p dist .build
./Engine/build.sh
stage="$(mktemp -d "$PWD/.build/package.XXXXXX")"
app="$stage/窗语开源版.app"
contents="$app/Contents"
res="$contents/Resources"
helper="$contents/Helpers"
bin=Engine/.build/release
mkdir -p "$contents/MacOS" "$res/Faces" "$res/ThirdParty" "$helper"
./Tools/notices.sh > "$stage/Dependencies.txt"
cmp Resources/ThirdParty/Dependencies.txt "$stage/Dependencies.txt" || {
    echo 'Dependency notices changed. Review ./Tools/notices.sh output before releasing.' >&2
    exit 1
}
cp Info.plist "$contents/"
cp LICENSE NOTICE Resources/Model{,Q4}.json "$res/"
cp Resources/Faces/{neutral,happy,laugh,shy,surprised,sad,angry,thinking,troubled,sleepy}.png "$res/Faces/"
cp Resources/ThirdParty/{Dependencies,MissionHub-LICENSE,MissionHub-NOTICE,muse-talk-LICENSE}.txt "$res/ThirdParty/"
cp "$bin/VoiceEngine" "$helper/"
strip -S -x "$helper/VoiceEngine"
# Only ship resources used by our integration. OuteTTS and Maya2 data stay out.
for bundle in swift-crypto_Crypto.bundle swift-transformers_Hub.bundle; do
    cp -R "$bin/$bundle" "$res/"
    ln -s "../Resources/$bundle" "$helper/$bundle"
done
cp Engine/.build/mlx.metallib "$res/"
ln -s ../Resources/mlx.metallib "$helper/mlx.metallib"
codesign --force --sign - "$helper/VoiceEngine"
icons="$stage/AppIcon.iconset"
mkdir -p "$icons"
swiftc -swift-version 5 -target arm64-apple-macos14 -module-cache-path .build/Modules Sources/Portrait.swift Tools/AppIcon.swift -o "$stage/AppIcon"
"$stage/AppIcon" "$stage/portrait.png"
for size in 16 32 128 256 512; do
    for factor in 1 2; do
        suffix=""
        if [ "$factor" = 2 ]; then suffix="@2x"; fi
        edge=$((size*factor))
        sips -s format png -z "$edge" "$edge" "$stage/portrait.png" --out "$icons/icon_${size}x${size}$suffix.png" >/dev/null
    done
done
iconutil -c icns "$icons" -o "$contents/Resources/AppIcon.icns"
swiftc -swift-version 5 -target arm64-apple-macos14 -module-cache-path .build/Modules -O \
    -file-prefix-map "$PWD=/src" Sources/*.swift -o "$contents/MacOS/WindowTalkOSS"
plutil -lint "$contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict --verbose=1 "$app"
python3 Tools/audit.py app "$app"
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
archive="WindowTalk-OSS-$version-arm64.zip"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$stage/$archive"
python3 Tools/audit.py app "$stage/$archive"
if [ -d "dist/窗语开源版.app" ]; then mv "dist/窗语开源版.app" "$stage/previous"; fi
mv "$app" dist/
mv "$stage/$archive" dist/
echo "Built dist/$archive"
