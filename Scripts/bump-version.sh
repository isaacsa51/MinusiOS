#!/usr/bin/env bash
#
# Reads and bumps the app version held in Config/Version.xcconfig.
#
#   ./Scripts/bump-version.sh                 # print the current version
#   ./Scripts/bump-version.sh build           # APP_BUILD + 1 (same version)
#   ./Scripts/bump-version.sh 1.1.0           # set APP_VERSION, APP_BUILD = 1
#   ./Scripts/bump-version.sh 1.1.0 --keep-build
#
# Every upload to App Store Connect needs a build number nobody has used
# before, so `build` is the one you run before each TestFlight upload.

set -euo pipefail

repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
config="$repo_root/Config/Version.xcconfig"

if [[ ! -f "$config" ]]; then
    echo "error: $config not found" >&2
    exit 1
fi

read_value() {
    sed -n -E "s/^[[:space:]]*$1[[:space:]]*=[[:space:]]*([^[:space:]]+).*/\1/p" "$config" | head -1
}

write_value() {
    local key="$1" value="$2"
    sed -i '' -E "s|^([[:space:]]*$key[[:space:]]*=[[:space:]]*).*|\1$value|" "$config"
}

version="$(read_value APP_VERSION)"
build="$(read_value APP_BUILD)"

if [[ -z "$version" || -z "$build" ]]; then
    echo "error: APP_VERSION or APP_BUILD missing from $config" >&2
    exit 1
fi

case "${1-}" in
    "")
        echo "$version ($build)"
        exit 0
        ;;
    build)
        write_value APP_BUILD "$((build + 1))"
        echo "$version ($((build + 1)))"
        ;;
    [0-9]*)
        new_version="$1"
        if [[ ! "$new_version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]]; then
            echo "error: '$new_version' is not a version like 1.2 or 1.2.3" >&2
            exit 1
        fi
        write_value APP_VERSION "$new_version"
        if [[ "${2-}" == "--keep-build" ]]; then
            echo "$new_version ($build)"
        else
            write_value APP_BUILD 1
            echo "$new_version (1)"
        fi
        ;;
    *)
        sed -n '3,12p' "${BASH_SOURCE[0]}" | sed 's|^# \{0,1\}||'
        exit 1
        ;;
esac
