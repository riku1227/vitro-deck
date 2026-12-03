#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: Scripts/fork_build_and_run.sh [--release] [--run]"
    echo "Builds and checks VitroDeck. Use --run to launch it after validation."
    echo "Set FORK_SIGN_IDENTITY to a stable code signing identity, or omit it for ad-hoc signing."
}

configuration=Debug
run_app=false
while (($#)); do
    case "$1" in
        --release) configuration=Release ;;
        --run) run_app=true ;;
        -h|--help) usage; exit 0 ;;
        *) usage >&2; exit 2 ;;
    esac
    shift
done

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$repo_root"

identity="${FORK_SIGN_IDENTITY:--}"
if [[ -z "${FORK_SIGN_IDENTITY:-}" ]]; then
    echo 'Using ad-hoc signing. For stable macOS permissions, set FORK_SIGN_IDENTITY to a certificate name or SHA-1.' >&2
    echo 'Run security find-identity -v -p codesigning to list available identities.' >&2
fi

build_args=(
    -project macos-dock-cc-v2.xcodeproj
    -scheme macos-dock-cc-v2
    -configuration "$configuration"
    -derivedDataPath build/DerivedData
    -destination 'platform=macOS'
    "CODE_SIGN_IDENTITY=$identity"
    CODE_SIGNING_ALLOWED=YES
    CODE_SIGN_STYLE=Manual
)
xcodebuild "${build_args[@]}" build

app_path="$(xcodebuild "${build_args[@]}" -showBuildSettings -json | python3 -c '
import json
from pathlib import Path
import sys

for entry in json.load(sys.stdin):
    settings = entry["buildSettings"]
    if entry["target"] == "macos-dock-cc-v2":
        print(Path(settings["TARGET_BUILD_DIR"]) / settings["FULL_PRODUCT_NAME"])
        break
else:
    sys.exit("Cannot resolve the VitroDeck app target")
')"
python3 Scripts/check_fork_hygiene.py --app "$app_path"

if "$run_app"; then
    /usr/bin/open "$app_path"
fi
