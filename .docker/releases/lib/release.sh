#!/usr/bin/env bash

# release.sh — Pick and fetch a pinned release asset
#
# The release installers take their architecture's pin and fetch its tarball
# through this, so the pin's shape and the checksum refusal each have one owner.
#
# Usage (in caller):
#   source "$(dirname "${BASH_SOURCE[0]}")/lib/release.sh"
#   release_split <pin> [<what>]                         # "<tag> <sha256>"
#   release_pin <name> <arch> <pin-amd64> <pin-arm64>    # "<tag> <sha256>"
#   release_fetch <url> <sha256> <file>
#   release_check <sha256> <file>
#
# Environment:
#   FETCH — optional; command run as `${FETCH} <url> <file>` (default: wget).
#           A seam for tests

# release_split <pin> [<what>] — print "<tag> <sha256>" for a pin,
# <tag>@sha256:<hex>, the tag as its release names it. <what> names the pin in
# the refusal.
release_split() {
  if [[ ! "$1" =~ ^([^@[:space:]]+)@sha256:([0-9a-f]{64})$ ]]; then
    echo "ERROR: ${2:+${2} }'$1' is not a release pin (<tag>@sha256:<hex>)" >&2
    return 1
  fi
  printf '%s %s\n' "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}"
}

# release_pin <name> <arch> <pin-amd64> <pin-arm64> — release_split <arch>'s
# pin, <arch> being Docker's TARGETARCH
release_pin() {
  local name="$1" arch="$2" pin
  case "${arch}" in
    amd64) pin="$3" ;;
    arm64) pin="$4" ;;
    *)
      echo "ERROR: no ${name} release for ${arch}" >&2
      return 1
      ;;
  esac
  release_split "${pin}" "${name}'s ${arch} pin"
}

_release_wget() {
  wget --no-verbose -O "$2" "$1"
}

# release_fetch <url> <sha256> <file> — fetch <url> to <file>, and fail unless
# the file's checksum is <sha256>
release_fetch() {
  local url="$1" sha256="$2" file="$3"
  if ! "${FETCH:-_release_wget}" "${url}" "${file}"; then
    echo "ERROR: could not fetch ${url}" >&2
    return 1
  fi
  release_check "${sha256}" "${file}"
}

# release_check <sha256> <file> — fail unless <file>'s checksum is <sha256>
release_check() {
  local sha256="$1" file="$2"
  if ! printf '%s  %s\n' "${sha256}" "${file}" | sha256sum -c -; then
    echo "ERROR: $(basename "${file}") does not match its pinned checksum" >&2
    return 1
  fi
}
