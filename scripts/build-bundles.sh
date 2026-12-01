#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
project=$(pwd -P)
plugin=plugins/cooking-done
version=$(sed -n 's/^  "version": "\([^"]*\)",$/\1/p' "$plugin/.codex-plugin/plugin.json")
test -n "$version"

mkdir -p dist
staging=$(mktemp -d)
trap 'rm -r -- "$staging"' EXIT

for target in linux/amd64 linux/arm64 darwin/amd64 darwin/arm64 windows/amd64 windows/arm64; do
    os=${target%/*}
    arch=${target#*/}
    label=$os
    binary=cooking-done
    if [ "$os" = darwin ]; then label=macos; fi
    if [ "$os" = windows ]; then binary=cooking-done.exe; fi

    tree=$staging/$label-$arch
    package=$tree/$plugin
    mkdir -p "$tree/.agents/plugins" "$tree/.claude-plugin" \
        "$package/.codex-plugin" "$package/.claude-plugin" "$package/hooks" "$package/assets"
    cp .agents/plugins/marketplace.json "$tree/.agents/plugins/"
    cp .claude-plugin/marketplace.json "$tree/.claude-plugin/"
    cp "$plugin/.codex-plugin/plugin.json" "$package/.codex-plugin/"
    cp "$plugin/.claude-plugin/plugin.json" "$package/.claude-plugin/"
    cp "$plugin/hooks/codex.json" "$package/hooks/"
    sed "s@/hooks/cooking-done\"@/hooks/$binary\"@g" "$plugin/hooks/claude.json" > "$package/hooks/claude.json"
    cp "$plugin/assets/microwave.wav" "$package/assets/"
    awk '
        /^## / { repository_only = ($0 == "## Download" || $0 == "## Build from source") }
        !repository_only
    ' README.md > "$tree/README.md"

    echo "Building $label/$arch"
    GOOS=$os GOARCH=$arch CGO_ENABLED=0 go build -trimpath -ldflags "-s -w" \
        -o "$package/hooks/$binary" ./engine
    chmod 755 "$package/hooks/$binary"

    archive=cooking-done-$version-$label-$arch.zip
    (cd "$tree" && zip -qr "$staging/$archive" .agents .claude-plugin plugins README.md)
    mv "$staging/$archive" "$project/dist/$archive"

    # Keep the existing source checkout installable on the developer's POSIX host.
    if [ "$os" != windows ] && [ "$os/$arch" = "$(go env GOHOSTOS)/$(go env GOHOSTARCH)" ]; then
        cp "$package/hooks/$binary" "$plugin/hooks/$binary"
        chmod 755 "$plugin/hooks/$binary"
    fi
done
