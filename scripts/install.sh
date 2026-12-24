#!/bin/sh
# Usage: sh install.sh [--version TAG] [--install-dir DIR] [--from-source] [--no-path-update]
set -eu

repo=https://github.com/nyaaarc/kicad-blood
blood_version=0.0.22

die() { printf 'kicad-blood: %s\n' "$*" >&2; exit 1; }

download() {
    curl -sSL --proto '=https' --retry 3 -o "$2" -w '%{http_code}' "$1"
}

install_release() {
    case "$(uname -s) $(uname -m)" in
        'Linux x86_64'|'Linux amd64') platform=linux-x86_64 ;;
        'Linux aarch64'|'Linux arm64') platform=linux-arm64 ;;
        'Darwin arm64') platform=macos-arm64 ;;
        *) from_source=1; return ;;
    esac
    asset=kicad-blood-$platform.tar.gz
    if [ "$version" = latest ]; then
        base=$repo/releases/latest/download
    else
        base=$repo/releases/download/$version
    fi
    archive=$tmp/$asset
    status=$(download "$base/$asset" "$archive")
    case $status in
        200) ;;
        404) from_source=1; return ;;
        *) die "Cannot download $asset (HTTP $status)" ;;
    esac

    status=$(download "$base/SHA256SUMS.txt" "$tmp/sums")
    [ "$status" = 200 ] || die "Cannot download SHA256SUMS.txt (HTTP $status)"
    expected=$(awk -v asset="$asset" '
        { sub(/\r$/, "") }
        NF == 2 && ($2 == asset || $2 == "*" asset) {
            count++
            if (length($1) == 64 && $1 ~ /^[[:xdigit:]]+$/) hash = tolower($1)
        }
        END { if (count != 1 || !hash) exit 1; print hash }
    ' "$tmp/sums") || die "Missing or ambiguous SHA-256 for $asset"
    if command -v sha256sum >/dev/null 2>&1; then
        actual=$(sha256sum < "$archive")
    elif command -v shasum >/dev/null 2>&1; then
        actual=$(shasum -a 256 < "$archive")
    else
        die 'Install sha256sum or shasum to verify the download'
    fi
    [ "${actual%% *}" = "$expected" ] || die "SHA-256 mismatch for $asset"

    # Stream only the expected member, never extract archive paths or symlinks.
    tar -xzOf "$archive" kicad-blood > "$tmp/kicad-blood"
    [ -s "$tmp/kicad-blood" ] || die "Missing executable in $asset"
    install -m 755 "$tmp/kicad-blood" "$exe"
}

find_checkout() {
    dir=$(pwd -P)
    while [ "$dir" != / ]; do
        if [ -f "$dir/workspace.blood" ] && [ -f "$dir/package.blood" ] &&
            grep -Eq '^[[:space:]]*name:[[:space:]]*"kicad-blood"' "$dir/package.blood"; then
            printf '%s\n' "$dir"
            return
        fi
        dir=$(dirname "$dir")
    done
}

install_source() {
    PATH="${BLOOD_HOME:-$HOME/.blood}/bin:$PATH"
    export PATH
    if ! command -v blood >/dev/null 2>&1; then
        url=https://raw.githubusercontent.com/anomalyco/blood/v$blood_version/tools/install/install.sh
        status=$(download "$url" "$tmp/install.sh")
        [ "$status" = 200 ] || die "Cannot download Blood installer (HTTP $status)"
        sh "$tmp/install.sh" --version "$blood_version"
    fi
    src=
    if [ "$version" = latest ]; then src=$(find_checkout); fi
    if [ -z "$src" ]; then
        src=$tmp/src
        if [ "$version" = latest ]; then
            git clone --depth 1 "$repo.git" "$src"
        else
            git clone --depth 1 --branch "$version" "$repo.git" "$src"
            git -C "$src" show-ref --verify --quiet "refs/tags/$version" ||
                die "No such release tag: $version"
        fi
    fi
    printf 'Building kicad-blood from %s\n' "$src"
    (cd "$src" && blood build --release -o "$exe")
}

path_hint() {
    case ":$PATH:" in *":$install_dir:"*) return ;; esac
    quoted=$(printf '%s' "$install_dir" | sed "s/'/'\\\\''/g")
    line="export PATH='$quoted':\"\$PATH\""
    if [ "$update_path" = 1 ]; then
        case ${SHELL:-} in
            */zsh) profile=${ZDOTDIR:-$HOME}/.zshrc ;;
            */bash)
                profile=$HOME/.bashrc
                if [ "$(uname -s)" = Darwin ]; then profile=$HOME/.bash_profile; fi ;;
            */sh|*/dash|*/ksh|'') profile=$HOME/.profile ;;
            *) profile= ;;
        esac
        if [ -n "$profile" ] && ! grep -Fqx "$line" "$profile" 2>/dev/null; then
            printf '\n%s\n' "$line" >> "$profile" || printf 'Could not update %s\n' "$profile" >&2
        fi
    fi
    printf 'For this session: %s\n' "$line"
}

main() {
    version=latest
    install_dir=$HOME/.local/bin
    from_source=0
    update_path=1
    while [ "$#" -gt 0 ]; do
        case $1 in
            --version) [ "$#" -ge 2 ] || die 'Missing version'; version=$2; shift 2 ;;
            --install-dir) [ -n "${2:-}" ] || die 'Missing install directory'; install_dir=$2; shift 2 ;;
            --from-source) from_source=1; shift ;;
            --no-path-update) update_path=0; shift ;;
            -h|--help) echo 'Usage: install.sh [--version TAG|latest] [--install-dir DIR] [--from-source] [--no-path-update]'; exit 0 ;;
            *) die "Unknown option: $1" ;;
        esac
    done
    case $version in ''|[!a-zA-Z0-9]*|*[!a-zA-Z0-9._+-]*) die 'Expected a release tag or latest' ;; esac
    case $install_dir in /*) ;; *) install_dir=$PWD/$install_dir ;; esac
    case $install_dir in *:*|*'
'*) die 'Install directory cannot contain a colon or newline' ;; esac
    mkdir -p "$install_dir"
    exe=$install_dir/kicad-blood
    tmp=$(mktemp -d "${TMPDIR:-/tmp}/kicad-blood.XXXXXXXX")
    trap 'rm -rf "$tmp"' EXIT
    trap 'exit 1' HUP INT TERM
    if [ "$from_source" = 0 ]; then install_release; fi
    if [ "$from_source" = 1 ]; then install_source; fi
    "$exe" --version
    printf 'Installed %s\n' "$exe"
    path_hint
    printf 'Next: kicad-blood mcp serve\n'
}

main "$@"
