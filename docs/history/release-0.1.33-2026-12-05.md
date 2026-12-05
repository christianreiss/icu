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
  on icu.uggs.io and GitHub. Fedora 44 and 45 have no client package
  (the client is built for fc42 and fc43 only).
