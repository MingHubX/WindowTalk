#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p dist .build
version="$(plutil -extract CFBundleShortVersionString raw Info.plist)"
name="WindowTalk-OSS-$version"
stage="$(mktemp -d "$PWD/.build/source.XXXXXX")"
root="$stage/$name"
mkdir -p "$root"/{Sources,Tests,Tools,docs,Resources/Faces,Resources/ThirdParty,Engine/Sources/VoiceEngine}
cp .gitignore LICENSE NOTICE README.md Info.plist build.sh verify.sh "$root/"
cp Sources/*.swift "$root/Sources/"
cp Tests/Verify.swift "$root/Tests/"
cp Tools/{AppIcon.swift,notices.sh,source.sh,audit.py} "$root/Tools/"
cp docs/{day,evening,night}.png docs/voice.md "$root/docs/"
cp Resources/Model{,Q4}.json "$root/Resources/"
cp Resources/Faces/{neutral,happy,laugh,shy,surprised,sad,angry,thinking,troubled,sleepy}.png "$root/Resources/Faces/"
cp Resources/ThirdParty/{Dependencies,MissionHub-LICENSE,MissionHub-NOTICE,muse-talk-LICENSE}.txt "$root/Resources/ThirdParty/"
cp Engine/{Package.swift,Package.resolved,build.sh,metal.sh} "$root/Engine/"
cp Engine/Sources/VoiceEngine/App.swift "$root/Engine/Sources/VoiceEngine/"
python3 Tools/audit.py source "$root"
ditto -c -k --norsrc --noextattr --noacl --keepParent "$root" "$stage/$name-source.zip"
python3 Tools/audit.py source "$stage/$name-source.zip"
mv "$stage/$name-source.zip" dist/
echo "Built dist/$name-source.zip"
