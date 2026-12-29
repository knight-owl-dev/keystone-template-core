# Release Installers

What the image installs from an upstream release rather than a package archive. Each `install-<name>.sh` runs in its own
Dockerfile stage, fetches the tarball built for the image's architecture, and refuses it unless it matches the pinned
checksum; `lib/release.sh` owns the pin's shape and that refusal.

Moving a pin: [Pandoc and pandoc-lint](https://keystone.knight-owl.dev/engine/runtime-image/#pandoc-and-pandoc-lint).
