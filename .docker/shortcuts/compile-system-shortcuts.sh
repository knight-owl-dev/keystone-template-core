#!/usr/bin/env bash
set -euo pipefail

# compile-system-shortcuts.sh — Check the system shortcuts and write the system set
#
# Runs in the runtime stage, from the engine root, after .pandoc/ is copied in.
# Each fragment goes through the hop, then all of them through the compiler in
# system mode, which writes the system set publish.sh hands every book's
# compile. Any diagnostic fails the image build, a warning included: it would
# otherwise reach every book, whose author can't edit the fragment it names.
#
# Usage: compile-system-shortcuts.sh

# shellcheck source=../../.pandoc/lib/yaml.sh
source .pandoc/lib/yaml.sh
# shellcheck source=../../.pandoc/lib/shortcuts-hop.sh
source .pandoc/lib/shortcuts-hop.sh

work=$(mktemp -d)
trap 'rm -rf "${work}"' EXIT
mkdir "${work}/hops"

# No fragment leaves the hops empty, which the compiler refuses.
status=0
failed=$(shortcuts_hop_all .pandoc/system-shortcuts "${work}/hops") || status=$?
if ((status == YAML_REFUSED)); then
  echo "ERROR: yq refused ${failed}" >&2
  exit 1
elif ((status != 0)); then
  fault=$(yaml_fault "${status}")
  echo "ERROR: the shortcuts hop failed: ${fault}" >&2
  exit 1
fi

export KEYSTONE_WARNING_SINK="${work}/warnings.sink"
pandoc lua .pandoc/filters/shortcuts-compile.lua system "${work}/hops" .pandoc/system-set.json
if [[ -s "${KEYSTONE_WARNING_SINK}" ]]; then
  echo "ERROR: the system shortcuts compiled with warnings" >&2
  exit 1
fi
