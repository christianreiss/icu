# Build environment for the ICU client on Debian 13 (trixie).
# Debian's rustc (1.85) is older than rust-version 1.98, so the toolchain comes
# from the official rust image, which is itself trixie-based.
FROM docker.io/library/rust:1.98.1-trixie
# License tooling, pinned (packaging/build.sh runs it in this image). First, so
# that changes to the package list below do not recompile it.
RUN cargo install --locked cargo-deny@0.20.2 \
 && cargo install --locked --features cli cargo-about@0.9.2 \
 && rm -rf /usr/local/cargo/registry
RUN apt-get update \
 && apt-get install -y --no-install-recommends \
      clang cmake pkg-config meson ninja-build libpipewire-0.3-dev \
      libxkbcommon-dev libwayland-dev libegl-dev libx11-dev \
      llvm nasm linux-libc-dev \
 && rm -rf /var/lib/apt/lists/*
# No libabsl-dev on purpose: without a system abseil, webrtc-audio-processing
# builds the pinned abseil of its meson wrap and links it statically. Debian
# and Ubuntu put the abseil release into the package name (libabsl20240722,
# libabsl20260107, ...), so a dynamically linked client would install only on
# the one release it was built on. (The runtime library libabsl20240722 still
# comes in through libpipewire-0.3-dev -> libwebrtc-audio-processing-1-3; without
# headers, pkg-config files and the unversioned .so it cannot be linked.)
RUN ! pkg-config --exists absl_base && test ! -e /usr/include/absl
# webrtc-audio-processing-sys expects rust-objcopy in the rustc sysroot
# (docs/reference/client.md §12); here it lives inside the container only.
RUN d="$(rustc --print sysroot)/lib/rustlib/x86_64-unknown-linux-gnu/bin" \
 && mkdir -p "$d" && ln -sfn "$(command -v llvm-objcopy)" "$d/rust-objcopy"
ENV CARGO_HOME=/cargo PATH=/usr/local/cargo/bin:$PATH
