#!/usr/bin/env bash

# require-valid-yaml.sh — Refuse an author's YAML file the build can't read
#
# A file that doesn't parse, or one the build can't open, is refused with yq's
# report under the message: the line and column, or the reason. A pandoc.yaml
# Pandoc can't read as metadata is refused with Pandoc's. yaml.sh checks and
# converts; this file maps its statuses to each file's refusal, or to the
# engine part at fault. One function per file, so each refusal can be called
# whole, its remedy and page included.
#
# Usage: source .pandoc/lib/require-valid-yaml.sh
#        require_user_metadata_yaml [<path>]
#        read_font_registry_yaml <path> <lua>
#        read_shortcuts_yaml <path> <hop>
#   A metadata path defaults to where the build finds the file, which every
#   build reads, so an absent or empty one is refused. An absent or empty
#   shortcuts.yaml or registry has nothing to parse and passes. The font
#   registry is hopped into <lua> (yaml_hop), for fonts/registry.lua to judge,
#   and an absent or empty one writes none.
#   shortcuts.yaml is read once, into the hop the compile reads, so its refusal
#   comes from reading it to <hop>.

# shellcheck source=diagnostics.sh
source "$(dirname "${BASH_SOURCE[0]}")/diagnostics.sh"
# shellcheck source=yaml.sh
source "$(dirname "${BASH_SOURCE[0]}")/yaml.sh"

# _refuse_yaml <path> <name> <report> [fail flags…]
_refuse_yaml() {
  local path="$1" name="$2" report="$3"
  shift 3
  # yq names the path it read, which for pandoc.yaml is its mount point in the
  # container; the author knows the file by its own name.
  fail --problem "${name} contains invalid YAML" --verbatim "${report//"${path}"/"${name}"}" "$@"
}

# _refuse_unreadable <path> <name> <report>
_refuse_unreadable() {
  local path="$1" name="$2" report="$3"
  fail --problem "the build has no permission to read ${name}" \
    --verbatim "${report//"${path}"/"${name}"}" \
    --remedy "Give your user read access to the file." \
    --see "https://keystone.knight-owl.dev/errors/invalid-yaml/#the-build-has-no-permission-to-read-your-file"
}

# _engine_fault <status> <report> [<lua>]
_engine_fault() {
  local fault
  fault=$(yaml_fault "$1" "${3:-}")
  fail --problem "the engine failed: ${fault}" --verbatim "$2"
}

# _require_yaml <path> <name> [fail flags…]
#   The flags finish the parse refusal; the one-document refusal is the same for
#   every file. An empty document counts: resolve-metadata.sh reads each of
#   pandoc.yaml's, so one would reset what came before.
_require_yaml() {
  local path="$1" name="$2"
  shift 2
  local report status=0
  report=$(yaml_check "${path}" 2>&1) || status=$?
  case "${status}" in
    0) ;;
    "${YAML_REFUSED}") _refuse_yaml "${path}" "${name}" "${report}" "$@" ;;
    "${YAML_UNREADABLE}") _refuse_unreadable "${path}" "${name}" "${report}" ;;
    "${YAML_MANY_DOCUMENTS}")
      fail --problem "${name} holds more than one YAML document" \
        --remedy "Remove each '---' line that starts another document." \
        --see "https://keystone.knight-owl.dev/errors/invalid-yaml/#your-file-holds-more-than-one-document"
      ;;
    *) _engine_fault "${status}" "${report}" ;;
  esac
}

# _require_no_merge_key <path>
#   Pandoc keeps a merge key as a key named `<<` and yq merges it, so pandoc.yaml
#   holding one would read differently on each side.
_require_no_merge_key() {
  local path="$1" lines line
  lines=$(yaml_merge_keys "${path}" 2>&1) || _engine_fault "$?" "${lines}"
  [[ -n "${lines}" ]] || return 0
  local offenders=()
  while IFS= read -r line; do
    offenders+=(--offenders "line ${line}")
  done <<< "${lines}"
  fail --problem "pandoc.yaml uses a YAML merge key, which Pandoc doesn't merge" \
    "${offenders[@]}" \
    --remedy "Write out the keys each '<<' would bring in." \
    --see "https://keystone.knight-owl.dev/errors/invalid-yaml/#a-merge-key-in-your-metadata"
}

# Pandoc's exit status when it can't read a file's YAML metadata.
_PANDOC_YAML_REFUSED=64

# pandoc_read_metadata <path>
#   Pandoc's read of <path> as metadata alone: its report on stderr, its status
#   returned. Public, as yaml_check is, so a test without Pandoc stands in for it.
pandoc_read_metadata() {
  pandoc --metadata-file="$1" -t native -s -f markdown /dev/null > /dev/null
}

# _require_pandoc_metadata <path>
#   Pandoc reads pandoc.yaml after Keystone's own reads, so a file it would
#   refuse, such as one setting a key twice, is refused here first. Its report
#   is quoted, as its rule for which keys repeat is the one that holds.
_require_pandoc_metadata() {
  local path="$1" report status=0
  report=$(pandoc_read_metadata "${path}" 2>&1) || status=$?
  case "${status}" in
    0) ;;
    "${_PANDOC_YAML_REFUSED}")
      fail --problem "Pandoc can't read pandoc.yaml as metadata" \
        --verbatim "${report//"${path}"/pandoc.yaml}" \
        --remedy "Fix what Pandoc's report names; for a key set twice, keep one." \
        --see "https://keystone.knight-owl.dev/errors/invalid-yaml/#pandoc-cant-read-your-metadata"
      ;;
    *)
      fail --problem "the engine failed: Pandoc exited ${status} reading pandoc.yaml" \
        --verbatim "${report}"
      ;;
  esac
}

require_user_metadata_yaml() {
  local path="${1:-.pandoc/metadata/user-metadata.yaml}"
  if ! yaml_present "${path}"; then
    fail --problem "user-metadata.yaml is missing or empty (bind-mounted from pandoc.yaml)" \
      --remedy "Make sure it exists and carries your document metadata." \
      --see "https://keystone.knight-owl.dev/errors/missing-metadata/#the-metadata-file-is-missing-or-empty"
  fi
  _require_yaml "${path}" "pandoc.yaml" \
    --remedy "Fix the syntax error." \
    --see "https://keystone.knight-owl.dev/errors/invalid-yaml/#your-metadata-file-doesnt-parse"
  _require_no_merge_key "${path}"
  _require_pandoc_metadata "${path}"
}

# _read_hop <path> <lua> <name> <see>
#   Hops an author's file into <lua> and refuses one it can't carry, linking its
#   manual section, <see>. The hop counts documents itself, so a second one is
#   no refusal here. A file that doesn't parse is refused as such; one that
#   parses stopped the hop on an alias inside the anchor it names, or a merge
#   key on something other than a map.
_read_hop() {
  local path="$1" lua="$2" name="$3" see="$4"
  local report status=0
  report=$(yaml_hop "${path}" "${lua}" 2>&1) || status=$?
  case "${status}" in
    0) ;;
    "${YAML_REFUSED}")
      local check=0
      yaml_check "${path}" 2> /dev/null || check=$?
      if ((check == YAML_REFUSED)); then
        _refuse_yaml "${path}" "${name}" "${report}" \
          --remedy "Fix the syntax error, or remove the file." --see "${see}"
      else
        local line
        line=$(yaml_error_line "${report}")
        fail --problem "${name} uses an alias or merge key the build can't read" \
          --verbatim "${line}" \
          --remedy "Point each alias at an anchor that doesn't hold it, and merge only maps." \
          --see "${see}"
      fi
      ;;
    "${YAML_UNREADABLE}") _refuse_unreadable "${path}" "${name}" "${report}" ;;
    *) _engine_fault "${status}" "${report}" "${lua}" ;;
  esac
}

read_shortcuts_yaml() {
  _read_hop "${1:?usage: read_shortcuts_yaml <path> <hop>}" \
    "${2:?usage: read_shortcuts_yaml <path> <hop>}" \
    shortcuts.yaml \
    "https://keystone.knight-owl.dev/errors/invalid-yaml/#your-shortcuts-file-doesnt-parse"
}

read_font_registry_yaml() {
  local path="${1:?usage: read_font_registry_yaml <path> <lua>}"
  local lua="${2:?usage: read_font_registry_yaml <path> <lua>}"
  yaml_present "${path}" || return 0
  _read_hop "${path}" "${lua}" fonts/fonts-registry.yaml \
    "https://keystone.knight-owl.dev/errors/invalid-yaml/#your-font-registry-doesnt-parse"
}
