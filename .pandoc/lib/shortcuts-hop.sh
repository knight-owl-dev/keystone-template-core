#!/usr/bin/env bash

# shortcuts-hop.sh — Carry the system shortcut fragments into Lua data
#
# Usage: source .pandoc/lib/shortcuts-hop.sh
#        shortcuts_hop_all <yaml-dir> <lua-dir>
#   Hops each <yaml-dir>/*.yaml to <lua-dir>/<name>.lua — the system fragments,
#   as every caller reads them. Stops at the first failure with its status,
#   printing the file on stdout. No fragment writes no hop.

# shellcheck source=yaml.sh
source "$(dirname "${BASH_SOURCE[0]}")/yaml.sh"

shortcuts_hop_all() {
  local fragments="${1:?usage: shortcuts_hop_all <yaml-dir> <lua-dir>}"
  local hops="${2:?usage: shortcuts_hop_all <yaml-dir> <lua-dir>}"
  local yaml status
  for yaml in "${fragments}"/*.yaml; do
    # An unmatched glob stays literal; it names no fragment.
    [[ -e "${yaml}" ]] || continue
    status=0
    yaml_hop "${yaml}" "${hops}/$(basename "${yaml}" .yaml).lua" || status=$?
    if ((status != 0)); then
      printf '%s\n' "${yaml}"
      return "${status}"
    fi
  done
}
