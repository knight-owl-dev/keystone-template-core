#!/usr/bin/env bash
set -euo pipefail

# install-pandoc-lint.sh — Install a pinned pandoc-lint release
#
# Runs in the Docker `pandoc-lint` stage. Fetches the release tarball built for
# the image's architecture, refuses it unless it matches the pinned checksum,
# and unpacks it into <dest>: the binary, its license, its notices and SOURCE.
#
# Environment:
#   FETCH — optional; the command lib/release.sh fetches with (default: wget)
#
# Usage: install-pandoc-lint.sh <arch> <pin-amd64> <pin-arm64> <dest>
#   <arch>  — Docker's TARGETARCH: amd64 or arm64

# shellcheck source=lib/release.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/release.sh"

USAGE="usage: install-pandoc-lint.sh <arch> <pin-amd64> <pin-arm64> <dest>"

if [[ $# -ne 4 ]]; then
  echo "ERROR: expected 4 arguments, got $#" >&2
  echo "  ${USAGE}" >&2
  exit 2
fi

arch="$1"
dest="$4"
pin="$(release_pin pandoc-lint "${arch}" "$2" "$3")"
read -r tag sha256 <<< "${pin}"

# The release names its builds after Node's architectures, Docker after Go's.
name="pandoc-lint-${tag}-linux-${arch/amd64/x64}"
url="https://github.com/knight-owl-dev/prettier-plugin-pandoc/releases/download/${tag}/${name}.tar.gz"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

release_fetch "${url}" "${sha256}" "${work}/${name}.tar.gz"

mkdir -p "${dest}"
# As root, tar restores the owner the release recorded, which may be the
# publisher account's uid and would leave the binary writable at publish time.
tar -xzf "${work}/${name}.tar.gz" -C "${dest}" --strip-components=1 --no-same-owner
