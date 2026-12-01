#!/bin/sh
set -eu

fail() {
    printf 'Cooking Done Plugin: %s\n' "$*" >&2
    exit 1
}

select_bundle() {
    case "$(uname -s)/$(uname -m)" in
        Linux/x86_64)
            platform=linux-amd64
            checksum=9894129850e17c2d0434612a22af4c04a7e366a371ce4915563eb6ae7b97a2ce
            ;;
        Linux/aarch64|Linux/arm64)
            platform=linux-arm64
            checksum=a23e52b15162fb5c9562e4c5e1ff6706ea74fc0ce9843ad7d31332a8fb6b85ba
            ;;
        Darwin/x86_64)
            platform=macos-amd64
            checksum=77c26626d980bf9e67713e01f72f3f14ad382b8ba194948afe9307e0cb934bd9
            ;;
        Darwin/arm64)
            platform=macos-arm64
            checksum=8db281e07a0e1f3bea9120ea7a8881086dd8fe2fce78f0b71235091f86a86fc5
            ;;
        *) fail 'Use the PowerShell installer on native Windows. This installer supports macOS, Linux, and WSL on x64 and ARM64.' ;;
    esac
}

cleanup() {
    if [ -n "$download_dir" ]; then rm -r -- "$download_dir"; fi
    if [ -n "$catalog_dir" ]; then rm -r -- "$catalog_dir"; fi
}

prepare_bundle() {
    for candidate in "$root/bundles/$asset".*; do
        if [ -f "$candidate/.bundle-sha256" ] &&
           [ "$(cat "$candidate/.bundle-sha256")" = "$checksum" ] &&
           [ -x "$candidate/plugins/cooking-done/hooks/cooking-done" ] &&
           [ -f "$candidate/plugins/cooking-done/assets/microwave.wav" ]; then
            bundle=$candidate
            return
        fi
    done

    command -v unzip >/dev/null 2>&1 || fail 'The system unzip command is required. You can also extract the ZIP manually from GitHub.'
    download_dir=$(mktemp -d "$root/bundles/$asset.XXXXXX")
    archive=$download_dir/bundle.zip
    printf 'Downloading CookingDone %s for %s…\n' "$version" "$platform"
    curl --proto '=https' -fsSL --retry 2 --connect-timeout 15 --max-time 120 \
        -o "$archive" "$repository/$bundle_commit/dist/$asset.zip"
    if command -v sha256sum >/dev/null 2>&1; then
        digest=$(sha256sum "$archive")
    elif command -v shasum >/dev/null 2>&1; then
        digest=$(shasum -a 256 "$archive")
    else
        fail 'The system sha256sum or shasum command is required to verify the download.'
    fi
    [ "${digest%% *}" = "$checksum" ] || fail 'The downloaded ZIP failed its SHA-256 check.'
    unzip -q "$archive" -d "$download_dir"
    rm -- "$archive"
    printf '%s\n' "$checksum" > "$download_dir/.bundle-sha256"
    bundle=$download_dir
    download_dir=
}

write_catalogs() {
    mkdir -p "$root/.agents/plugins" "$root/.claude-plugin"
    catalog_dir=$(mktemp -d "$root/.catalogs.XXXXXX")
    relative_bundle=./bundles/${bundle##*/}
    sed "s@\./plugins/cooking-done@$relative_bundle/plugins/cooking-done@g" \
        "$bundle/.agents/plugins/marketplace.json" > "$catalog_dir/codex.json"
    sed "s@\./plugins/cooking-done@$relative_bundle/plugins/cooking-done@g" \
        "$bundle/.claude-plugin/marketplace.json" > "$catalog_dir/claude.json"
    mv -f "$catalog_dir/codex.json" "$root/.agents/plugins/marketplace.json"
    mv -f "$catalog_dir/claude.json" "$root/.claude-plugin/marketplace.json"
}

register_marketplace() {
    if output=$("$client" plugin marketplace add "$root" 2>&1); then
        return
    fi
    case "$client:$output" in
        codex:*"marketplace 'cooking-done-local' is already added from a different source"*)
            manifest=.agents/plugins/marketplace.json
            old_root=$(codex plugin marketplace list | sed -n 's/^cooking-done-local[[:space:]][[:space:]]*//p')
            ;;
        claude:*'Marketplace "cooking-done-local" is already added from a different source (dir:'*)
            manifest=.claude-plugin/marketplace.json
            old_root=${output#*"(dir:"}
            old_root=${old_root%"). To use this source instead,"*}
            set -- --scope user
            ;;
        *) fail "$output" ;;
    esac

    # Move only the known, unmodified marketplace from a manual install.
    if [ -z "$old_root" ] || ! cmp -s "$old_root/$manifest" "$bundle/$manifest"; then
        fail "CookingDone is registered from a different marketplace. Review it with '$client plugin marketplace list'."
    fi
    "$client" plugin marketplace remove cooking-done-local "$@"
    if ! "$client" plugin marketplace add "$root"; then
        "$client" plugin marketplace add "$old_root" || true
        fail 'Could not register the downloaded marketplace.'
    fi
}

install_codex() {
    if command -v codex >/dev/null 2>&1; then
        register_marketplace
        codex plugin add cooking-done@cooking-done-local
    else
        # Encode the local path before passing it to the desktop app.
        path=$(printf '%s' "$root/.agents/plugins/marketplace.json" | od -An -v -tx1 | tr '\n' ' ' | awk '{for (i=1; i<=NF; i++) printf "%%%s", $i}')
        link="codex://plugins/cooking-done?marketplacePath=$path"
        case "$platform" in
            macos-*) open "$link" || fail "Open the plugin page in the ChatGPT desktop app: $link" ;;
            *) xdg-open "$link" || fail "Open the plugin page in the ChatGPT desktop app: $link" ;;
        esac
        printf 'Select Install in the ChatGPT desktop app.\n'
    fi
    printf 'Reopen Codex and review and trust CookingDone’s UserPromptSubmit and Stop hooks.\n'
}

main() {
    [ "$#" -eq 1 ] || fail 'Usage: install.sh codex|claude'
    client=$1
    case "$client" in
        codex) ;;
        claude) command -v claude >/dev/null 2>&1 || fail 'Install Claude Code first, then rerun this command.' ;;
        *) fail 'Usage: install.sh codex|claude' ;;
    esac
    version=0.4.0
    bundle_commit=baf6111e38c3c39b2533f7fdfe6900e9d1586cf2
    repository=https://raw.githubusercontent.com/mesutfd/cooking-done-plugin
    select_bundle
    asset=cooking-done-$version-$platform
    root=${XDG_DATA_HOME:-"$HOME/.local/share"}/cooking-done-plugin
    mkdir -p "$root/bundles"
    root=$(cd "$root" && pwd -P)
    download_dir=
    catalog_dir=
    trap cleanup EXIT
    trap 'exit 1' HUP INT TERM
    prepare_bundle
    write_catalogs
    case "$client" in
        codex) install_codex ;;
        claude)
            register_marketplace
            claude plugin install cooking-done@cooking-done-local --scope user
            printf 'Start a fresh Claude Code session or open a local session in Claude Desktop’s Code tab.\n'
            ;;
    esac
    printf 'CookingDone files: %s\n' "$bundle"
}

main "$@"
