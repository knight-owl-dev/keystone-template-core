#!/usr/bin/env bash
set -euo pipefail

# install-pandoc.sh — Install a pinned Pandoc release
#
# Runs in the Docker `pandoc` stage. Fetches the release tarball built for the
# image's architecture, refuses it unless it matches the pinned checksum, and
# installs its statically linked binary as <dest>/pandoc.
#
# Environment:
#   FETCH — optional; the command lib/release.sh fetches with (default: wget)
#
# Usage: install-pandoc.sh <arch> <pin-amd64> <pin-arm64> <dest>
#   <arch>  — Docker's TARGETARCH: amd64 or arm64

# shellcheck source=lib/release.sh
source "$(dirname "${BASH_SOURCE[0]}")/lib/release.sh"

USAGE="usage: install-pandoc.sh <arch> <pin-amd64> <pin-arm64> <dest>"

if [[ $# -ne 4 ]]; then
  echo "ERROR: expected 4 arguments, got $#" >&2
  echo "  ${USAGE}" >&2
  exit 2
fi

arch="$1"
dest="$4"
pin="$(release_pin Pandoc "${arch}" "$2" "$3")"
read -r version sha256 <<< "${pin}"

name="pandoc-${version}-linux-${arch}"
url="https://github.com/jgm/pandoc/releases/download/${version}/${name}.tar.gz"

work="$(mktemp -d)"
trap 'rm -rf "${work}"' EXIT

release_fetch "${url}" "${sha256}" "${work}/${name}.tar.gz"

tar -xzf "${work}/${name}.tar.gz" -C "${work}"
mkdir -p "${dest}"
cp "${work}/pandoc-${version}/bin/pandoc" "${dest}/pandoc"
