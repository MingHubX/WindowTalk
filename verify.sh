#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/Verify.app/Contents/{MacOS,Resources}
cp -R Resources/. .build/Verify.app/Contents/Resources/
swiftc -swift-version 5 -target arm64-apple-macos14 -module-cache-path .build/Modules Sources/{Core,LidMonitor,Companion,Audio,VoiceModel,Playback,Session,Portrait,BayView,Room,Panels}.swift Tests/Verify.swift -o .build/Verify.app/Contents/MacOS/Verify
.build/Verify.app/Contents/MacOS/Verify "$@"
