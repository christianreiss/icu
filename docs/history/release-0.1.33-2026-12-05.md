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
