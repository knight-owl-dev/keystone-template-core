#!/usr/bin/env bash

# stage-fonts.sh — Stage the font files a build reads, under the names it reads them by
#
# PDF and EPUB read each font file by the name the registry stages it under
# (fonts/registry.lua staged_name, which says why), so every file gets a symlink
# here under that name, and the link is what a build is given: fontspec reads
# the folder as its Path, and an EPUB embeds each link. Pandoc names an EPUB's
# archive entry after the file it is handed, which is how a license arrives
# under its font's name, once per face it covers.
#
# The contract with the enumerator: a row is `<source-path>\0<staged-name>\0`,
# written to the file named by KEYSTONE_FONT_ROWS, each name once. NUL, because
# a source path can hold any other byte. The enumerator itself arrives as
# arguments rather than hard-coded, as it does for .docker/fonts/extract-fonts.sh
# and for the reason that header gives.
#
# Side effects:
#   • exports KEYSTONE_FONT_ROWS, and the enumerator writes that file
#   • runs the enumerator as the build stage "Collecting your fonts"
#   • creates <tmpdir>/fonts/ and one symlink in it per row, and exports
#     KEYSTONE_STAGED_FONTS, that folder, for fontspec to read as its Path
#   • writes the file KEYSTONE_STAGED_LIST names and exports it: one staged link
#     per line, in row order, for an EPUB to embed
#   • ends the build, through progress_fail, on an enumerator that exits
#     non-zero, and through fail on a link that cannot be made
#
# Usage: source .pandoc/lib/stage-fonts.sh
#        stage_fonts <tmpdir> <enumerator-command> [args...]
#        then: readarray -t fonts < "${KEYSTONE_STAGED_LIST}"
#   Sourced rather than run, and the list written rather than printed: read
#   through a command substitution, a fail in here would end only that subshell
#   and leave a half-staged folder reported nowhere.

# fail comes from diagnostics.sh, progress_phase and progress_fail from
# progress.sh. Sourced here rather than relied on from the caller: publish.sh
# happens to source both above this file, and nothing states or checks that
# order.
# shellcheck source=diagnostics.sh
source "$(dirname "${BASH_SOURCE[0]}")/diagnostics.sh"
# shellcheck source=progress.sh
source "$(dirname "${BASH_SOURCE[0]}")/progress.sh"

# The rows go to a file because progress_phase leaves a command's stdout alone
# and writes the stage line to it, so rows sent there would reach the terminal.
stage_fonts() {
  local tmpdir="$1"
  shift

  KEYSTONE_FONT_ROWS="${tmpdir}/font-rows"
  export KEYSTONE_FONT_ROWS

  if ! progress_phase "Collecting your fonts" "$@"; then
    progress_fail --problem "publishing failed while collecting your fonts" \
      --see "https://keystone.knight-owl.dev/errors/build-stopped/"
  fi

  KEYSTONE_STAGED_FONTS="${tmpdir}/fonts/"
  export KEYSTONE_STAGED_FONTS
  mkdir -p "${KEYSTONE_STAGED_FONTS}"

  # Truncated rather than appended to, so the list holds this call's staging
  # and nothing else.
  KEYSTONE_STAGED_LIST="${tmpdir}/fonts.list"
  export KEYSTONE_STAGED_LIST
  : > "${KEYSTONE_STAGED_LIST}"

  local source name
  while IFS= read -r -d '' source && IFS= read -r -d '' name; do
    if ! ln -s "${source}" "${KEYSTONE_STAGED_FONTS}${name}"; then
      fail --problem "publishing failed while staging '${source}'"
    fi
    printf '%s\n' "${KEYSTONE_STAGED_FONTS}${name}" >> "${KEYSTONE_STAGED_LIST}"
  done < "${KEYSTONE_FONT_ROWS}"
}
