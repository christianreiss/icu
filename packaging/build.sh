#!/usr/bin/env bash
# Builds the icu-server and icu (client) rpm/deb packages into dist/<version>/,
# with BUILDINFO.linux (commit, compilers, the packages of this run) and
# SHA256SUMS over the BUILDINFO files there and what they list
# (packaging/checksums.sh): packages of an earlier run or release iteration
# stay in the directory but are neither listed nor published.
#
#   packaging/build.sh                 # everything, then smoke tests
#   DISTS="fc43" packaging/build.sh    # subset of client distros
#
# Environment:
#   RELEASE=1          package release (iteration)
#   DISTS="fc42 fc43 debian13"        client distros (smoke-tested with the server)
#   SERVER_DISTS="debian12 alma10"    smoke-tested with the server package only
#   DEB_CLIENT_DISTS="ubuntu2404 ubuntu2604 ubuntu2610"
#                      smoke-tested with the server and the Debian 13 client
#   SKIP_TESTS=1       skip `cargo test --workspace` on the host
#   SKIP_SMOKE=1       skip packaging/smoke.sh
#   ALLOW_DIRTY=1      build from a dirty working tree (never for a release:
#                      BUILDINFO says DIRTY, packaging/release.sh refuses it)
#
# Needs only podman on the host (plus cargo for the tests). The server is one
# static musl binary for both formats; the client is built per distro because
# it links pipewire and libstdc++, on Fedora also the distro's abseil (the
# Debian client links abseil statically, see client-debian.Containerfile).
set -euo pipefail

cd "$(dirname "$0")/.."
ROOT=$PWD

[ -z "${ICU_UPDATE_ACCEPTANCE_ROOT:-}" ] || {
    echo "private update acceptance channels are forbidden in release packages" >&2
    exit 1
}

RELEASE=${RELEASE:-1}
DISTS=${DISTS:-"fc42 fc43 debian13"}
RUST_ALPINE=docker.io/library/rust:1.98.1-alpine
NFPM_IMAGE=docker.io/goreleaser/nfpm:v2.47.0
CARGO_CACHE=icu-cargo-cache

VERSION=$(sed -n '/^\[workspace.package\]/,/^\[/s/^version *= *"\(.*\)"/\1/p' Cargo.toml)
[ -n "$VERSION" ] || { echo "cannot read version from Cargo.toml" >&2; exit 1; }
OUT=dist/$VERSION
WORK=target/pkg
# nfpm writes here first, so this run's packages are known by name.
STAGE=$WORK/out

log() { printf '\n==> %s\n' "$*"; }

# Label relabeling (:Z) of the whole repo is slow and races between
# containers; disable SELinux separation for these throwaway build containers.
# Build scripts and proc macros run in here: the source (with .git) is
# mounted read-only, target/ is the one writable place, and .local/ (test
# credentials) is hidden behind an empty tmpfs.
run() {
    local hide=()
    if [ -d "$ROOT/.local" ]; then hide=(--mount 'type=tmpfs,destination=/src/.local,notmpcopyup'); fi
    podman run --rm --security-opt label=disable \
        --label "net.icu.build-run=${ICU_BUILD_RUN_ID:-standalone}" \
        -v "$ROOT":/src:ro -v "$ROOT/target":/src/target "${hide[@]}" -w /src \
        -v "$CARGO_CACHE":/cargo -e CARGO_HOME=/cargo \
        "$@"
}

dist_image()  { echo "icu-build-$1"; }
dist_format() { case $1 in fc*) echo rpm ;; debian*) echo deb ;; *) return 1 ;; esac; }
dist_release() {
    case $1 in
        fc*) echo "$RELEASE.$1" ;;
        debian*) echo "$RELEASE+deb${1#debian}" ;;
    esac
}

if [ "${ALLOW_DIRTY:-0}" != 1 ] && [ -n "$(git status --porcelain)" ]; then
    echo "working tree is dirty; commit first or set ALLOW_DIRTY=1" >&2
    exit 1
fi

COMMIT=$(git rev-parse HEAD)

mkdir -p "$OUT" "$WORK"
rm -rf "$STAGE" "$WORK"/rustc-* "$WORK/musl-version"
mkdir -p "$STAGE"
podman volume exists "$CARGO_CACHE" || podman volume create "$CARGO_CACHE" >/dev/null

# First, before any build script or proc macro of a dependency runs (host
# tests, container builds): cargo deny and cargo about only read metadata.
log "supply chain: cargo deny (advisories, bans, licenses, sources) + cargo about"
LICENSES_FILE=$WORK/THIRD-PARTY-LICENSES
podman build -q -f packaging/containers/client-debian.Containerfile \
    -t "$(dist_image debian13)" packaging/containers >/dev/null
run -e CARGO_TARGET_DIR=/src/target/pkg-debian13 "$(dist_image debian13)" bash -euc '
    cargo deny --locked check
    cargo about generate --locked --fail packaging/about.hbs -o target/pkg/THIRD-PARTY-LICENSES'
# Fonts embedded in the client binary are not crates; add their license.
{
    printf '\n%s\n%s\nUsed by:\n  - Inter (crates/icu-client/assets/fonts/inter, embedded)\n\n' \
        '------------------------------------------------------------------------------' \
        'SIL Open Font License 1.1 (OFL-1.1)'
    cat crates/icu-client/assets/fonts/inter/LICENSE.txt
} >> "$LICENSES_FILE"
grep -q 'webrtc-audio-processing' "$LICENSES_FILE" \
    || { echo "THIRD-PARTY-LICENSES lacks webrtc-audio-processing" >&2; exit 1; }

if [ "${SKIP_TESTS:-0}" != 1 ]; then
    log "cargo test --workspace"
    cargo test --workspace --locked
fi

log "server: static musl binary"
# Profile release-server: release with panic = "unwind", so a panic ends one
# connection instead of the whole server (Cargo.toml). The binary contains
# musl libc: the libc.a of the Rust musl target (self-contained; the link
# trace `-Wl,-t` in this image names it, not Alpine's musl-dev), whose
# version.lo carries the musl version.
run -e CARGO_TARGET_DIR=/src/target/musl "$RUST_ALPINE" sh -euc '
    apk add --no-cache musl-dev >/dev/null
    rustc -V > target/pkg/rustc-server
    libc=$(rustc --print sysroot)/lib/rustlib/x86_64-unknown-linux-musl/lib/self-contained/libc.a
    ar p "$libc" version.lo | grep -a -o -E "[0-9]+\.[0-9]+\.[0-9]+" | head -1 > target/pkg/musl-version
    cargo build --profile release-server --locked -p icu-server --target x86_64-unknown-linux-musl'
SERVER_BIN=target/musl/x86_64-unknown-linux-musl/release-server/icu-server
file "$SERVER_BIN" | grep -q 'static-pie linked' \
    || { echo "$SERVER_BIN is not static-pie" >&2; exit 1; }
# musl is MIT: its notice goes along, in the text of exactly this version
# (packaging/notices/musl-<version>-COPYRIGHT, from the musl release tag).
MUSL_VERSION=$(cat "$WORK/musl-version")
MUSL_NOTICE=packaging/notices/musl-$MUSL_VERSION-COPYRIGHT
[ -n "$MUSL_VERSION" ] || { echo "musl version not found in the target's libc.a" >&2; exit 1; }
[ -f "$MUSL_NOTICE" ] \
    || { echo "no notice for musl $MUSL_VERSION: add its COPYRIGHT as $MUSL_NOTICE" >&2; exit 1; }
{
    printf '\n%s\n%s\nUsed by:\n  - musl libc %s (statically linked into icu-server)\n\n' \
        '------------------------------------------------------------------------------' \
        'MIT License (MIT)' "$MUSL_VERSION"
    cat "$MUSL_NOTICE"
} >> "$LICENSES_FILE"
grep -q "musl libc $MUSL_VERSION" "$LICENSES_FILE" \
    || { echo "THIRD-PARTY-LICENSES lacks musl libc" >&2; exit 1; }

for d in $DISTS; do
    log "client: build image for $d"
    case $d in
        fc*) podman build -q -f packaging/containers/client-fedora.Containerfile \
                 --build-arg FEDORA="${d#fc}" -t "$(dist_image "$d")" packaging/containers ;;
        debian13) podman build -q -f packaging/containers/client-debian.Containerfile \
                 -t "$(dist_image "$d")" packaging/containers ;;
        *) echo "unknown dist $d" >&2; exit 1 ;;
    esac >/dev/null

    log "client: cargo build for $d"
    # Runtime dependencies: every linked library (as rpm soname provides or
    # the owning deb package) plus what winit/wgpu dlopen at runtime.
    run -e CARGO_TARGET_DIR="/src/target/pkg-$d" -e DIST="$d" "$(dist_image "$d")" bash -euc '
        rustc -V > "/src/target/pkg/rustc-$DIST"
        cargo build --release --locked -p icu-client
        bin=$CARGO_TARGET_DIR/release/icu
        libs=$(ldd "$bin" | awk "/=> \\//{print \$1\" \"\$3}" | grep -v -e ld-linux -e linux-vdso)
        {
            echo "depends:"
            case $DIST in
                fc*)
                    echo "$libs" | awk "{print \"  - \" \$1 \"()(64bit)\"}"
                    printf "  - %s\n" vulkan-loader libxkbcommon libwayland-client ;;
                debian*)
                    echo "$libs" | while read -r _ path; do
                        dpkg -S "$(readlink -f "$path")" 2>/dev/null || dpkg -S "$path"
                    done | cut -d: -f1 | sort -u | sed "s/^/  - /"
                    printf "  - %s\n" libvulkan1 libxkbcommon0 libwayland-client0 ;;
            esac
        } > "/src/target/pkg/depends-$DIST.yaml"'
    if [ "$d" = debian13 ]; then
        # The Debian client links abseil statically (meson wrap of
        # webrtc-audio-processing, client-debian.Containerfile): no libabsl
        # package may be a dependency, and abseil's license goes along.
        if grep -q libabsl "$WORK/depends-$d.yaml"; then
            echo "client for $d depends on a libabsl package; abseil must be static" >&2; exit 1
        fi
        mapfile -t absl < <(find "target/pkg-$d/release/build" -maxdepth 6 \
            -path '*/out/webrtc-audio-processing/subprojects/abseil-cpp-*/LICENSE' | sort)
        absl_versions=$(printf '%s\n' "${absl[@]}" | sed -n 's|.*/abseil-cpp-\([^/]*\)/LICENSE$|\1|p' | sort -u)
        [ -n "$absl_versions" ] || { echo "abseil LICENSE not found in the $d build" >&2; exit 1; }
        [ "$(echo "$absl_versions" | wc -l)" = 1 ] \
            || { echo "several abseil builds in target/pkg-$d: ${absl_versions//$'\n'/ }" >&2; exit 1; }
        {
            printf '\n%s\n%s\nUsed by:\n  - abseil-cpp %s (through webrtc-audio-processing, statically linked into the Debian client)\n\n' \
                '------------------------------------------------------------------------------' \
                'Apache License 2.0 (Apache-2.0)' "$absl_versions"
            cat "${absl[0]}"
        } >> "$LICENSES_FILE"
    fi
done

# nfpm expands ${VAR} only in a few fields, not in contents paths, so the
# templates are rendered here. Paths in them are relative to the repo root.
render() {  # render <template> <out> VAR=value...
    local tpl=$1 out=$2; shift 2
    local sed_args=() kv
    for kv in "$@"; do sed_args+=(-e "s|\${${kv%%=*}}|${kv#*=}|g"); done
    sed "${sed_args[@]}" "$tpl" > "$out"
    if grep -n '\${' "$out"; then echo "unrendered variable in $out" >&2; exit 1; fi
}
nfpm() {  # nfpm <config> <format>
    podman run --rm --security-opt label=disable -v "$ROOT":/src -w /src \
        --label "net.icu.build-run=${ICU_BUILD_RUN_ID:-standalone}" \
        "$NFPM_IMAGE" package -f "$1" -p "$2" -t "$STAGE/"
}

log "nfpm: icu-server"
render packaging/nfpm/icu-server.yaml "$WORK/icu-server.yaml" \
    VERSION="$VERSION" RELEASE="$RELEASE" SERVER_BIN="$SERVER_BIN" LICENSES_FILE="$LICENSES_FILE"
for fmt in rpm deb; do
    nfpm "$WORK/icu-server.yaml" "$fmt"
done

for d in $DISTS; do
    log "nfpm: icu for $d"
    cfg=$WORK/icu-$d.yaml
    case $d in fc*) client_package_name=icu-client ;; *) client_package_name=icu ;; esac
    render packaging/nfpm/icu.yaml "$cfg" \
        VERSION="$VERSION" RELEASE="$(dist_release "$d")" CLIENT_PACKAGE_NAME="$client_package_name" \
        CLIENT_BIN="target/pkg-$d/release/icu" LICENSES_FILE="$LICENSES_FILE"
    cat "$WORK/depends-$d.yaml" >> "$cfg"
    nfpm "$cfg" "$(dist_format "$d")"
done

mapfile -t packages < <(cd "$STAGE" && ls)
mv -- "$STAGE"/* "$OUT"/
{
    echo "commit $COMMIT"
    if [ "${ALLOW_DIRTY:-0}" = 1 ]; then echo DIRTY; fi
    for f in "$WORK"/rustc-*; do echo "rustc ${f##*/rustc-}: $(cat "$f")"; done
    echo "musl server: $MUSL_VERSION"
    printf 'artifact %s\n' "${packages[@]}"
} > "$OUT/BUILDINFO.linux"
packaging/checksums.sh "$OUT"

if [ "${SKIP_SMOKE:-0}" != 1 ]; then
    VERSION=$VERSION RELEASE=$RELEASE DISTS=$DISTS SERVER_DISTS=${SERVER_DISTS-"debian12 alma10"} \
        DEB_CLIENT_DISTS=${DEB_CLIENT_DISTS-"ubuntu2404 ubuntu2604 ubuntu2610"} \
        packaging/smoke.sh
fi

log "done: $OUT"
ls -l "$OUT"
