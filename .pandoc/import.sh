#!/usr/bin/env bash
set -euo pipefail

# import.sh — Convert external documents into Markdown for use in Keystone
#
# Converts supported formats (DOCX, ODT, HTML, etc.) into Markdown using
# Pandoc. The input file must be placed in the artifacts/ directory first.
# Media assets (images, etc.) are extracted alongside the converted file.
#
# This is a convenience tool for authors migrating existing content into
# the Keystone chapter structure. The output still needs manual review —
# Pandoc's conversion is a starting point, not a final result.
#
# Called by the Makefile's `import` target via docker compose exec.
#
# Usage: .pandoc/import.sh <artifact-file.ext>
#
# Output:
#   ./artifacts/<basename>-imported.md      — converted Markdown
#   ./artifacts/<basename>-assets/          — extracted media (if any)
#   ./artifacts/<basename>-metadata.yaml    — document metadata (if any)

# Shell-side diagnostics: fail wraps the ERROR-print-and-exit boilerplate.
# shellcheck source=lib/diagnostics.sh
source .pandoc/lib/diagnostics.sh
# shellcheck source=lib/progress.sh
source .pandoc/lib/progress.sh

# Ensure input is provided
if [[ $# -lt 1 ]]; then
  fail --problem "usage: $0 <artifact-file.ext>"
fi

INPUT_ARTIFACT_FILEPATH="artifacts/$1"
FILENAME="$(basename -- "${INPUT_ARTIFACT_FILEPATH}")"
EXTENSION="${FILENAME##*.}"
BASENAME="${FILENAME%.*}"

# Normalize extension to lowercase
EXTENSION="$(echo "${EXTENSION}" | tr '[:upper:]' '[:lower:]')"

# Ensure the input file exists
if [[ ! -f "${INPUT_ARTIFACT_FILEPATH}" ]]; then
  fail --problem "input file not found: ${INPUT_ARTIFACT_FILEPATH}" \
    --see "https://keystone.knight-owl.dev/errors/import-failed/#the-document-isnt-there"
fi

# Define output path (output to ./artifacts from host perspective)
OUTPUT_PATH="artifacts"
mkdir -p "${OUTPUT_PATH}"
OUTPUT_FILE="${OUTPUT_PATH}/${BASENAME}-imported.md"
OUTPUT_MEDIA_PATH="${OUTPUT_PATH}/${BASENAME}-assets"
OUTPUT_METADATA="${OUTPUT_PATH}/${BASENAME}-metadata.yaml"

# Convert to Markdown. --sandbox confines the reader to the input file and its
# embedded media, so a hostile source doc can't read other container files via
# an include directive.
#
# The chapter is written without --standalone, which would open it with the
# document's metadata as a YAML block; a build refuses metadata in a chapter.
# A second read renders that metadata alone, as YAML in a file of its own,
# for the author to merge into pandoc.yaml.
#
# Each step returns on failure itself: the function runs as an `if` condition,
# where set -e does not apply. A metadata file from an earlier import goes
# first, so one that remains belongs to this document. The second read is
# quiet, its warnings being the first read's again.
import_document() {
  rm -f "${OUTPUT_METADATA}"
  pandoc "${INPUT_ARTIFACT_FILEPATH}" \
    --output="${OUTPUT_FILE}" \
    --extract-media="${OUTPUT_MEDIA_PATH}" \
    --sandbox || return

  local metadata
  metadata=$(pandoc "${INPUT_ARTIFACT_FILEPATH}" \
    --standalone \
    --to=markdown \
    --template=.pandoc/templates/metadata.json \
    --quiet \
    --sandbox | yq -p=json -o=yaml -P) || return
  if [[ "${metadata}" != "{}" ]]; then
    printf '%s\n' "${metadata}" > "${OUTPUT_METADATA}"
  fi
}

# Routed through progress for the same reason the publish path is: it is what
# relabels Pandoc's diagnostics, so an import reports in the same vocabulary as
# a build. Relayed, since Pandoc writes some failures to stdout. Reading a
# document names no stages worth reporting, so the whole conversion is one.
if ! progress_relay "Converting to Markdown" import_document; then
  progress_fail --problem "import failed while converting '${FILENAME}' to Markdown" \
    --see "https://keystone.knight-owl.dev/errors/import-failed/#the-conversion-fails"
fi

progress_flush
echo "OK: ${OUTPUT_FILE}"
if [[ -d "${OUTPUT_MEDIA_PATH}" ]]; then
  echo "  Media assets extracted to: ${OUTPUT_MEDIA_PATH}/"
fi
if [[ -f "${OUTPUT_METADATA}" ]]; then
  echo "  Metadata extracted to: ${OUTPUT_METADATA} (merge it into pandoc.yaml)"
fi
