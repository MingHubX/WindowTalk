#!/usr/bin/env python3
"""Offline release checks. Never print secrets or open other applications' data."""
import pathlib
import plistlib
import re
import sys
import zipfile

Path = pathlib.Path
SECRET = re.compile(rb"(?i)(?:sk-[A-Za-z0-9_-]{18,}|(?:ghp_|github_pat_|hf_)[0-9a-zA-Z_]{20,}|AKIA[A-Z0-9]{16}|-----BEGIN [A-Z ]{0,12}PRIVATE KEY-----|Bearer [a-zA-Z0-9_.-]{18,})")
PRIVATE = re.compile(rb"/(?:Users|home)/[^/\s\x00]+/|/private/(?:var/folders/|tmp/)[^/]+/")
EXCLUDED = re.compile(r"(?i)(^|/)(?:\.git|\.build|dist|Voices|Models|Rooms|__MACOSX|\.env[^/]*|journal[^/]*\.json|\._[^/]*)(?:/|$)|\.(?:safetensors|mp3|wav|m4a|aiff|flac|ogg|webp|db|sqlite|p12|key|pem|log|dmg|gguf|bin|onnx)$")


def check(items, app):
    seen = set()
    count = 0
    for name, data in items:
        if name in seen or name.startswith("/") or ".." in Path(name).parts or EXCLUDED.search(name):
            raise SystemExit("Unexpected release entry: " + name)
        seen.add(name)
        count += 1
        if SECRET.search(data) or PRIVATE.search(data):
            raise SystemExit("Possible secret or build path in " + name)
        if app and name.endswith(".json") and Path(name).name not in {
            "Model.json", "ModelQ4.json", "gpt2_tokenizer_config.json", "t5_tokenizer_config.json"
        }:
            raise SystemExit("Unexpected data file: " + name)
        if name.endswith("Dependencies.txt"):
            for credit in (b"Max-Planck-Society", b"Peter Bell", b"Niels Lohmann", b"Victor Zverovich", b"metal-cpp", b"SwiftCrypto"):
                if credit not in data:
                    raise SystemExit("Incomplete dependency notices")
        if name in ("Info.plist", "Contents/Info.plist"):
            if plistlib.loads(data)["CFBundleIdentifier"] != "com.minghubx.windowtalk.oss":
                raise SystemExit("Unexpected bundle identifier")
    prefix = "Contents/Resources/" if app else ""
    required = {prefix + f for f in ("LICENSE", "NOTICE")}
    resources = prefix if app else "Resources/"
    required.update(resources + "ThirdParty/" + f for f in (
        "MissionHub-LICENSE.txt", "MissionHub-NOTICE.txt", "Dependencies.txt", "muse-talk-LICENSE.txt"))
    required.update(resources + "Faces/" + f + ".png" for f in
                    "neutral happy laugh shy surprised sad angry thinking troubled sleepy".split())
    if app:
        required.update({"Contents/Info.plist", "Contents/MacOS/WindowTalkOSS",
                         "Contents/Helpers/VoiceEngine", prefix + "mlx.metallib"})
    else:
        required.update({"Info.plist", "README.md", "Sources/BayView.swift", "Engine/Package.resolved"})
    if not required.issubset(seen):
        raise SystemExit("Missing entries: " + str(sorted(required - seen)))
    print("PASS ·", count, "entries screened, required artwork and notices present")


def members(path):
    if path.is_dir():
        for file in path.rglob("*"):
            if file.is_symlink() and path.resolve() not in file.resolve(strict=True).parents:
                raise SystemExit("External symlink: " + file.name)
            if file.is_file():
                yield file.relative_to(path).as_posix(), file.read_bytes()
    else:
        with zipfile.ZipFile(path) as archive:
            roots = {n.split("/")[0] for n in archive.namelist()}
            if len(roots) != 1:
                raise SystemExit("Expected one release directory")
            for info in archive.infolist():
                if not info.is_dir():
                    yield info.filename.split("/", 1)[1], archive.read(info)


if __name__ == "__main__":
    if len(sys.argv) != 3 or sys.argv[1] not in {"app", "source"}:
        raise SystemExit("usage: audit.py {app|source} PATH")
    check(members(Path(sys.argv[2])), app=sys.argv[1] == "app")
