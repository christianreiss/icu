# ICU 0.1.33 — Debian package installs on Ubuntu again

The Debian client package (`icu_0.1.33-1+deb13_amd64.deb`) no longer depends
on a versioned abseil package. Up to 0.1.32 it required `libabsl20240722`, which
only Debian 13 and Ubuntu 25.10 ship. On Kubuntu/Ubuntu 26.04 (`libabsl20260107`)
`apt` refused the package. A user reported the problem, and it was reproduced
in an `ubuntu:26.04` container.

The client now links the abseil of webrtc-audio-processing's meson wrap
(20240722) statically, as the Windows client already did. The same `.deb`
installs and starts on Debian 13 and Ubuntu 24.04, 26.04 and 26.10. Its
glibc baseline is unchanged (`GLIBC_2.39`). The build fails if a `libabsl`
package reaches the dependencies again. The smoke tests install the package
on these Ubuntu releases. The Fedora packages and the server are unchanged
apart from the version.

Rollback: install the 0.1.32 package again. On Ubuntu 26.04 this brings
back the dependency error.

## Build and publication (2026-12-05/06)

- Tag `v0.1.33` (signed) on `027b4be`. That commit also fixes the Windows
  build for cargo 1.100, which the build host has had since 2026-12-01: cargo
  now keeps build-script output one directory deeper
  (`build/<crate>/<hash>/out`), and the abseil license search stopped at
  depth 6.
- `./build.sh --plain`: all tests, cargo deny, and the smoke tests on fc42,
  fc43, Debian 13, Debian 12, AlmaLinux 10 and Ubuntu 24.04/26.04/26.10
  passed; seven artifacts, checksums verified. Two earlier runs did not count:
  one stopped at a pre-existing flaky test
  (`the_end_packet_of_a_mute_carries_no_audio`, also flaky on 611be6d), and one
  hung for two hours in `apt-get update` (Debian mirror) in the Debian 12 smoke.
- icu.uggs.io: uploaded through the release API, `latest.json` switched to
  0.1.33; public SHA256SUMS identical to the build's.
- GitHub: release `v0.1.33` with all twelve files.
- RepoMan (repo.uggs.io), project `icu`: icu-server on almalinux-10, fedora-43,
  fedora-44, fedora-45, debian-bookworm, debian-trixie, ubuntu-noble,
  ubuntu-resolute; icu-client on fedora-43; the Debian client `icu` on
  debian-trixie and, new with this release, on ubuntu-noble and
  ubuntu-resolute. Checked from clean containers: `dnf install icu-client` on
  Fedora 43 and `apt-get install icu` on Ubuntu 26.04 install 0.1.33 and run.
- No RepoMan target exists for Fedora 42, so the fc42 client package is only
  on icu.uggs.io and GitHub. Fedora 44 has no client package. Fedora 45
  got one on 2026-12-08 (next section).

## Fedora 45 client rebuild (2026-12-08)

biest was to be upgraded from Fedora 43 to 45. The installed
`icu-client-0.1.33-1.fc43` requires the Fedora 43 abseil sonames
(`libabsl_*.so.2508.0.0`), and RepoMan had no client for Fedora 45, so the
upgrade would have removed the client. The fc45 package is a rebuild of the
unchanged tag source, not a new release:

- Built from `v0.1.33` (`027b4be`) in a separate worktree with
  `DISTS=fc45 SERVER_DISTS= DEB_CLIENT_DISTS= SKIP_TESTS=1 ALLOW_DIRTY=1
  packaging/build.sh`. The build image is `fedora:45` (rustc 1.100.0 from
  Fedora). The smoke test installed the package in a clean Fedora 45
  container and passed.
- `cargo deny` failed on three serde_json 1.0.151 advisories published after
  the release (RUSTSEC-2026-0649, -0650, -0659). They concern the tag's
  `Cargo.lock`, so the published 0.1.33 packages carry them too. For this
  rebuild only, the three IDs were added to `deny.toml` in the throwaway
  worktree (BUILDINFO says DIRTY). That change is **not** in the repository,
  so the next `./build.sh` fails at the deny step until serde_json is updated.
- Host tests (`cargo test --workspace`) did not run for this rebuild.
- Compared with the fc43 package, only the abseil requirements differ
  (Fedora 45's `libabsl_*.so.2605.0.0`, abseil-cpp 20260526, plus
  `libabsl_throw_delegate`). Files and scriptlets are identical.
- Signed with A9DEE75D (the key RepoMan accepts for `fedora-45-x86-64`) and
  published to RepoMan project `icu`, target `fedora-45-x86-64`. That was job
  `4bc974b1dc369b1bd98b3e9590fec676` and artifact
  `7ca2414c7c117007e8e0bcc3d71c8d82`, `icu-client-0.1.33-1.fc45.x86_64.rpm`,
  sha256 `8f7a18ee2fbbf961c2e03922d08568fc168d067a41ed30ebd6bdd6b5d35d4c70`.
  The public download has the same digest.
- Checked afterwards: `dnf5 repoquery --releasever=45 --repo=uggs` lists
  it, every requirement has a provider in Fedora 45's `fedora`/`updates`, and
  `dnf install icu-client` from repo.uggs.io in a clean `fedora:45`
  container installs and runs `icu --version`.
- The fc45 package is not on icu.uggs.io or GitHub. `packaging/build.sh`
  still defaults to fc42 and fc43.
