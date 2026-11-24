# ICU release instructions

- Every new ICU release must also be published to the [UGGs package repository](https://repo.uggs.io/) alongside the downloads at `icu.uggs.io`. Use the same release version and publish the signed RPMs to the matching RepoMan targets.
- Before calling the release complete, verify that the live RPM repository metadata lists the new version and that DNF can resolve `icu-client` on supported Fedora targets. If a matching target is unavailable, report the missing publication explicitly.
