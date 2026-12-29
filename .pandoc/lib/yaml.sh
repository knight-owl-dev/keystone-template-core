#!/usr/bin/env bash

# yaml.sh — Check a YAML file and carry it into Lua data
#
# A function returns a status, with yq's or the write's report, if any, on
# stderr; yaml_fault names what broke in the engine. Naming the author's file
# and refusing it is the caller's. yaml_to_lua is the engine's one route from
# YAML to Lua; a converter without its merge-key flag would read the same file
# differently.
#
# Usage: source .pandoc/lib/yaml.sh
#        yaml_present <path>
#   Succeeds when <path> is a regular file with content.
#        yaml_check <path>
#   Succeeds when <path> holds one document, or none; else YAML_REFUSED or
#   YAML_MANY_DOCUMENTS, or a status below.
#        yaml_merge_keys <path>
#   Prints the line of each merge key (`<<:`) at any depth, one per line.
#        yaml_to_lua <yaml> <lua> [<program.yq>]
#   Writes <yaml> to <lua>, for loadfile(<lua>, "t", {}), in one read. With no
#   program the chunk is the file itself, and a second document stops the read
#   as YAML_REFUSED; a program sees every document. A merge key yields to its
#   map's own keys, as the YAML spec has it. Its own read writes no comment
#   to the chunk; a program strips its own. A failure leaves <lua> as it was.
#        yaml_hop <yaml> <lua>
#   yaml_to_lua through yaml-hop.yq: the file beside what Lua would lose of it,
#   for a reader to judge (yaml-hop.yq owns the shape).
#        yaml_fault <status> [<lua>]
#   Names what broke for a status the engine caused, as a clause for the
#   caller's message.
#        yaml_error_line <report>
#   yq's first error line, out of the stack dump an endless alias ends in; else
#   the report's first line.
#
#   Without yq, yaml_check and yaml_to_lua return YAML_YQ_MISSING, though
#   yaml_check needs none for an empty file. A yq call that also fails on no
#   input is YAML_YQ_CALL_FAILED: a program missing or broken, or a flag yq
#   lacks. A file the build can't open is YAML_UNREADABLE, yq's report naming
#   why. A path that is no regular file reads as an empty one: Docker creates a
#   directory where a bind-mounted file is missing.

# Plain, as diagnostics.sh's constants are.
YAML_REFUSED=1        # yq refused the file, its report on stderr
YAML_LUA_FAILED=2     # <lua> could not be written
YAML_YQ_MISSING=3     # yq is missing
YAML_MANY_DOCUMENTS=4 # more than one; an empty one after the first counts
YAML_YQ_CALL_FAILED=5 # yq refused the call, its report on stderr
YAML_UNREADABLE=6     # the build can't read the file

yaml_present() {
  [[ -f "${1:?usage: yaml_present <path>}" && -s "$1" ]]
}

# _yaml_yq <path> <yq args…>
#   yq eval-all over <path>, its output on stdout. A failure is classified once
#   yq stops, so a valid file is read once: a call that also fails on no input
#   is the call's, with the call's report; otherwise the file's, unreadable or
#   refused, with the file's.
_yaml_yq() {
  local path="$1" status="${YAML_REFUSED}"
  shift
  yq eval-all "$@" -- "${path}" 2> /dev/null && return 0
  yq eval-all "$@" -- /dev/null > /dev/null || return "${YAML_YQ_CALL_FAILED}"
  # Opened as yq opens it, so whatever refused yq's read refuses this one.
  { : < "${path}"; } 2> /dev/null || status="${YAML_UNREADABLE}"
  # Read again for the file's report, which the first read dropped so a call's
  # failure never reports the file.
  yq eval-all "$@" -- "${path}" > /dev/null
  return "${status}"
}

yaml_check() {
  local path="${1:?usage: yaml_check <path>}"
  # An empty file holds no document, so it needs no yq.
  yaml_present "${path}" || return 0
  command -v yq > /dev/null || return "${YAML_YQ_MISSING}"
  local documents
  documents=$(_yaml_yq "${path}" '[.] | length') || return
  ((documents <= 1)) || return "${YAML_MANY_DOCUMENTS}"
}

yaml_merge_keys() {
  local path="${1:?usage: yaml_merge_keys <path>}"
  # An alias shows its anchor's keys again, hence unique.
  _yaml_yq "${path}" '
    [.. | select(kind == "map") | keys[] | select(tag == "!!merge") | line] |
    unique | .[]'
}

yaml_to_lua() {
  local yaml="${1:?usage: yaml_to_lua <yaml> <lua> [<program.yq>]}"
  local lua="${2:?usage: yaml_to_lua <yaml> <lua> [<program.yq>]}"
  local program="${3:-}"
  command -v yq > /dev/null || return "${YAML_YQ_MISSING}"
  yaml_present "${yaml}" || yaml=/dev/null
  local call=(
    --yaml-fix-merge-anchor-to-spec=true
    --output-format=lua
  )
  if [[ -n "${program}" ]]; then
    call+=(--from-file "${program}")
  else
    # Lua takes one chunk, and yq writes one per document. yq writes a comment
    # as a Lua comment, where `#[[` or `#[=[` opens a block hiding the data
    # after it.
    call+=('(... comments = "") | if di > 0 then error("more than one document") else . end')
  fi
  # The output is held until it is whole, so only yq's own failure counts; the
  # write is staged beside <lua>, so a failed one leaves no partial chunk.
  local chunk staged="${lua}.partial"
  chunk=$(_yaml_yq "${yaml}" "${call[@]}") || return
  # mv into a directory succeeds, leaving <lua> unwritten.
  [[ ! -d "${lua}" ]] || return "${YAML_LUA_FAILED}"
  if ! printf '%s\n' "${chunk}" > "${staged}" || ! mv "${staged}" "${lua}"; then
    rm -f "${staged}" 2> /dev/null
    return "${YAML_LUA_FAILED}"
  fi
}

_YAML_HOP_YQ="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/yaml-hop.yq"

yaml_hop() {
  local yaml="${1:?usage: yaml_hop <yaml> <lua>}" lua="${2:?usage: yaml_hop <yaml> <lua>}"
  yaml_to_lua "${yaml}" "${lua}" "${_YAML_HOP_YQ}"
}

yaml_fault() {
  local target="the Lua chunk"
  [[ -z "${2:-}" ]] || target="'$2'"
  case "${1:?usage: yaml_fault <status> [<lua>]}" in
    "${YAML_YQ_MISSING}") echo "yq is missing" ;;
    "${YAML_YQ_CALL_FAILED}") echo "yq refused the call" ;;
    "${YAML_UNREADABLE}") echo "a YAML file can't be read" ;;
    "${YAML_LUA_FAILED}") echo "${target} could not be written" ;;
    *) echo "status $1" ;;
  esac
}

yaml_error_line() {
  grep -m1 -E '^(Error|fatal error):' <<< "$1" || printf '%s\n' "${1%%$'\n'*}"
}
