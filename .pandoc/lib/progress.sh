#!/usr/bin/env bash

# progress.sh — Build progress, and the one owner of the build's tool streams
#
# A PDF build spends most of its wall time inside XeLaTeX, which prints nothing
# until it finishes. Pandoc reports its own stages — each filter, each LaTeX
# pass — but only under --verbose, which also dumps the generated .tex and the
# whole XeLaTeX log. So Pandoc runs under --verbose and this module reads its
# stderr, keeping the reportable records and dropping the dump.
#
# Owning that stream also puts Pandoc's diagnostics in Keystone's vocabulary:
# its `[WARNING]` prefix is swapped for `WARN:`, so a warning carries the same
# shape whichever world raised it. diagnostics.sh owns the shell's messages and
# filters/lib/errors.lua owns Lua's; this module owns those of the tools a build
# runs. Scope stops at the stream — severity policy, hints, and the strict gate
# stay with diagnostics.sh.
#
# A stopped run ends on its ERROR, after the stage marked `✗`, and its warnings
# stream wherever they occur. Pandoc logs no `[ERROR]` record in practice: it
# prints a failure as bare prose and exits. So the prose a run ends on is held
# for progress_fail to quote under the caller's ERROR; prose a record or a
# diagnostic follows was no run's last word, and streams then. A check's own
# ERROR is held the same way and printed under the `✗`. The findings of a
# phase's tool, such as the lint, are a report instead, and stream in file
# order. A `[ERROR]` record, carrying none of a Keystone ERROR's guidance, is
# quoted like prose.
#
# Progress is unlabeled on stdout. Pandoc's output and a relayed tool's join
# stderr — Pandoc writes some failures to stdout — while a phase's command keeps
# its stdout for the caller.
#
#   progress_pandoc [--no-read-stage] [--no-write-stage] <args...>
#                                    run Pandoc, reporting the stages it names
#   progress_phase <label> <cmd...>  run a command as one opaque stage
#   progress_relay <label> <cmd...>  a phase for a tool reporting on stdout
#   progress_now                     a start stamp for progress_duration
#   progress_duration <start>        elapsed since a stamp, formatted
#   progress_flush                   settle the folded stages still pending
#   progress_ok <artifact> <total>   the line a finished build ends on
#   progress_fail <callout...>       close a failed run's report, and exit
#
# A build split across two Pandoc runs reads as one: the first takes
# --no-write-stage and the second --no-read-stage, so the stretch between them,
# a hand-over the author never asked for, reports as nothing.
#
# progress_fail is how a caller frames the failure of the run it just made: it
# quotes the prose that run ended on, the only copy, under the caller's
# callouts — or, when the run ended on a check's own ERROR under the `✗`,
# exits on that, the frame having nothing to add. Verbose mode has neither,
# having streamed everything raw.
#
# Fast stages fold into one group, which spans runs until a slow stage settles
# it. A clean report ends with progress_flush, which prints the group a build
# ends on unless a slow stage came before it: the OK line then stands for it. A
# shell message between runs prints without flushing — the group is a summary,
# not a timeline, and a stop is a stop.
#
# A run sets its own INT and TERM traps, and resets both to the default when it
# returns.
#
# Environment:
#   KEYSTONE_PROGRESS — off | plain | auto | verbose (default auto)
#
# Usage: source .pandoc/lib/progress.sh

# shellcheck source=diagnostics.sh
source "$(dirname "${BASH_SOURCE[0]}")/diagnostics.sh"

# Stage labels, keyed by filter basename. The words are the author-facing build
# stages from the manual's error map, so a stage named here is the stage named
# there when something goes wrong: https://keystone.knight-owl.dev/errors/
#
# A stage with no entry there takes its wording from here instead; Typesetting
# is the one that always will, being LaTeX rather than Keystone.
#
# Keys are quoted because a hyphen in an unquoted subscript reads as
# subtraction: shfmt rewrites `[math-check]` to `[math - check]`.
declare -gA PROGRESS_STAGES=(
  ["positions"]="Reading line numbers"
  ["hooks"]="Rendering hooks"
  ["shortcuts"]="Expanding shortcuts"
  ["divs-resolve"]="Applying conditions"
  ["part-scan"]="Looking for parts"
  ["font-scan"]="Finding your fonts"
  ["write-media"]="Saving hook assets"
  ["keystone"]="Resolving configuration"
  ["settle-fields"]="Preparing titles & headings"
  ["settle-parts"]="Placing parts & chapters"
  ["divs-citations"]="Preparing citations"
  ["settle-bibliography"]="Settling the bibliography"
  ["settle-languages"]="Preparing languages"
  ["quote-marks"]="Setting quotation marks"
  ["divs-render"]="Running handlers"
  ["note-marks"]="Separating note marks"
  ["finalize-endnotes"]="Collecting endnotes"
  ["finalize-ruled-text"]="Highlighting & underlining"
  ["finalize-confined"]="Finalizing deferred content"
  ["page-furniture"]="Composing headers & footers"
  ["title-page"]="Setting the title page"
  ["document-properties"]="Setting document properties"
  ["math-check"]="Converting math"
  ["xmp-metadata"]="Embedding PDF metadata"
  ["citeproc"]="Resolving citations"
)

# A stage quicker than this earns no line of its own on a terminal; it folds
# into the summary below. Output stays proportional to what is actually slow.
PROGRESS_FOLD_SECONDS=1

# Umbrella for the folded stages. Generic because the set varies per build.
PROGRESS_FOLD_LABEL="Preparing your artifact"

# Pandoc names no record for reading the manuscript or writing the artifact, so
# these label the stretches around its named stages: reading before the first
# filter, writing after the last — for a PDF, the LaTeX source and the images it
# needs, ahead of typesetting. Which filter is last is known only once another
# record arrives, so the write opens after each one and the next filter retracts
# it unreported. Like the map's labels, these are stage headings in the
# error map.
PROGRESS_READ_LABEL="Reading your Markdown"
PROGRESS_WRITE_LABEL="Writing your artifact"

# Column the elapsed time starts at, wide enough for the longest label above
# plus a separating space. A label that outgrows it shifts its own duration
# right and breaks the column.
PROGRESS_LABEL_WIDTH=28

# ── Mode ──────────────────────────────────────────────────────────────

# progress_resolve_mode — set PROGRESS_MODE, the sole interpreter of
# KEYSTONE_PROGRESS. `auto` is a selector, not an outcome: it resolves to
# `styled` on a terminal and `plain` everywhere else, so the resolved set is
# off | plain | styled | verbose.
#
#   off      no --verbose and no stage reporting; relabeling still applies
#   plain    every stage keeps a line — a log wants the whole trace
#   styled   fast stages fold, and the running one ticks in place
#   verbose  the raw stream, for forensics; the only mode that bypasses here
#
# Assigns rather than prints: a rejected value has to stop the build, and
# `fail`'s exit inside a $(…) would end only that subshell, leaving the caller
# to carry on with an empty mode.
progress_resolve_mode() {
  local value="${KEYSTONE_PROGRESS:-auto}"
  case "${value,,}" in
    off | plain | verbose) PROGRESS_MODE="${value,,}" ;;
    auto) if [[ -t 1 ]]; then PROGRESS_MODE="styled"; else PROGRESS_MODE="plain"; fi ;;
    *)
      fail --problem "unknown KEYSTONE_PROGRESS value '${value}'" \
        --choices off --choices plain --choices auto --choices verbose \
        --code KC012
      ;;
  esac
}

# ── Elapsed time ──────────────────────────────────────────────────────

# progress_now — a start stamp to hand progress_duration later.
# EPOCHREALTIME is formatted with the shell's own radix character, so a comma
# locale yields "1756…,12". The substitution normalizes it at the point of
# capture — an LC_ALL prefix on the awk below would be too late, the shell
# having already expanded the value.
progress_now() {
  printf '%s' "${EPOCHREALTIME/,/.}"
}

# Seconds since a stamp, as a float.
_progress_span() {
  local now="${EPOCHREALTIME/,/.}"
  LC_ALL=C awk -v start="$1" -v now="${now}" \
    'BEGIN { printf "%.3f", now - start }'
}

# Render a span for display: tenths under a minute, whole seconds above it.
#   _progress_format <seconds>  →  "0.4s" | "31.2s" | "1m 04s"
_progress_format() {
  LC_ALL=C awk -v s="$1" 'BEGIN {
    if (s < 60) { printf "%.1fs", s }
    else { printf "%dm %02ds", int(s / 60), int(s) % 60 }
  }'
}

# progress_duration <start> — elapsed since a stamp, formatted.
progress_duration() {
  local seconds
  seconds=$(_progress_span "$1")
  _progress_format "${seconds}"
}

# ── Stream rendering ──────────────────────────────────────────────────

# Renderer state, file-scope because the helpers below read and assign it. The
# renderer runs in the caller's shell, so a build that renders twice (the EPUB
# expand pass, then the main pass) would inherit the first run's state —
# _progress_reset, called on entry, is what keeps the two independent. The
# folded group alone carries over, by design.
_progress_report=1   # report stages at all (0 for off)
_progress_styled=0   # fold fast stages and tick the running one in place
_progress_pandoc=1   # the run is Pandoc's, its records naming the stages (0 for a phase)
_progress_held=()    # the prose held since the last record
_progress_failure=() # Keystone's own ERROR lines, printed after the ✗
_progress_reported=0 # a failed run ended on one of them
_progress_scope=pass # where a line goes: pass | drop | hold | fail
_progress_stage=""   # label of the running stage, empty when none
_progress_gap=0      # the running stage is the write, which a filter retracts
_progress_start=""   # its start stamp
_progress_fold=0     # summed seconds of the folded stages
_progress_folded=0   # how many folded, so an empty group prints nothing
_progress_slow=0     # a stage has settled on a line of its own
_progress_live=0     # a tick is currently drawn and needs clearing
_progress_fifo=""    # scratch dir holding the stream FIFO, swept by a trap
_progress_pid=""     # the running command, killed by the same trap
_progress_reads=1    # the run opens on the read stage (0 for --no-read-stage)
_progress_writes=1   # it closes on the write stage (0 for --no-write-stage)

_progress_reset() {
  _progress_report=1
  _progress_styled=0
  _progress_pandoc=1
  _progress_held=()
  _progress_failure=()
  PROGRESS_REASON=""
  _progress_reported=0
  _progress_scope=pass
  _progress_stage=""
  _progress_gap=0
  _progress_start=""
  _progress_live=0
}

# Erase the in-place line so nothing lands on top of it. The next tick redraws.
_progress_clear() {
  if ((_progress_live)); then
    printf '\r\033[K'
    _progress_live=0
  fi
}

# A line of the rendered stream, Pandoc's or a relayed tool's, on stderr.
_progress_pass() {
  _progress_clear
  echo "$1" >&2
}

# A settled stage, unlabeled on stdout: ✓ finished, ✗ is where a build died.
# The one owner of the stage line's shape.
#   _progress_settled <marker> <label> <seconds>
_progress_settled() {
  local shown
  shown=$(_progress_format "$3")
  _progress_clear
  printf '  %s %-*s %s\n' "$1" "${PROGRESS_LABEL_WIDTH}" "$2" "${shown}"
}

# Redraw the running stage with its elapsed time. Driven by the read timeout,
# so a silent stretch still shows the clock moving.
_progress_tick() {
  [[ -n "${_progress_stage}" ]] || return 0
  local shown
  shown=$(progress_duration "${_progress_start}")
  printf '\r\033[K  ⋯ %-*s %s' "${PROGRESS_LABEL_WIDTH}" "${_progress_stage}" "${shown}"
  _progress_live=1
}

_progress_fold_flush() {
  ((_progress_folded)) || return 0
  _progress_settled "✓" "${PROGRESS_FOLD_LABEL}" "${_progress_fold}"
  _progress_fold=0
  _progress_folded=0
}

# _progress_stage_begin <label> [gap] — gap 1 opens a stage a filter retracts.
_progress_stage_begin() {
  # off suppresses stage reporting everywhere, phases included. Refusing to open
  # a stage is the whole of it: nothing opened can later settle or tick.
  ((_progress_report)) || return 0
  _progress_stage_end
  _progress_stage="$1"
  _progress_start=$(progress_now)
  _progress_gap="${2:-0}"
  # A gap draws no tick on opening: most last milliseconds between two filters,
  # and drawing one would flash its label. The heartbeat draws one that lasts.
  if ((_progress_styled && ! _progress_gap)); then
    _progress_tick
  fi
  return 0
}

# Drop the write when a filter follows it: that gap was no write at all.
_progress_gap_retract() {
  ((_progress_gap)) || return 0
  _progress_stage=""
  _progress_gap=0
}

# Close the running stage: fold it when it was quick enough to be noise,
# otherwise flush whatever folded before it and give it a line.
_progress_stage_end() {
  [[ -n "${_progress_stage}" ]] || return 0
  local seconds
  seconds=$(_progress_span "${_progress_start}")

  if ((_progress_styled)) && LC_ALL=C awk -v s="${seconds}" \
    -v limit="${PROGRESS_FOLD_SECONDS}" 'BEGIN { exit !(s < limit) }'; then
    _progress_fold=$(LC_ALL=C awk -v a="${_progress_fold}" -v b="${seconds}" \
      'BEGIN { printf "%.3f", a + b }')
    # Assignment rather than ((n++)), whose value is the pre-increment 0 on the
    # first fold — a zero is a non-zero exit status, which `set -e` would take
    # as a failure and kill the renderer mid-stream.
    _progress_folded=$((_progress_folded + 1))
  else
    _progress_fold_flush
    _progress_settled "✓" "${_progress_stage}" "${seconds}"
    _progress_slow=1
  fi

  _progress_stage=""
  _progress_gap=0
}

# Map a filter path to its stage label, falling back to the bare stem so a
# filter added without an entry above reads plainly instead of breaking.
_progress_label() {
  local stem
  stem=$(basename "$1" .lua)
  echo "${PROGRESS_STAGES[${stem}]:-${stem}}"
}

# The records worth reporting. Everything else Pandoc logs at INFO is its own
# detail — `Loaded <file> from <path>` alone fires once per resource — and we
# turned --verbose on for our purposes, so silence is the right default. This is
# the only place upstream wording is matched, and a rename costs a stage line
# rather than correctness: _progress_label falls back to the filter's own name.
_progress_info() {
  local msg="$1"
  local label
  case "${msg}" in
    'Running filter '*)
      _progress_gap_retract
      label=$(_progress_label "${msg#'Running filter '}")
      _progress_stage_begin "${label}"
      ;;
    'Completed filter '*)
      # Without a write stage the filter's stage stays open: a failure past the
      # last filter is marked in the last stage the run reported.
      if ((_progress_writes)); then
        _progress_stage_begin "${PROGRESS_WRITE_LABEL}" 1
      fi
      ;;
    '[makePDF] LaTeX run number '*)
      _progress_stage_begin "Typesetting (pass ${msg##* })"
      ;;
  esac
}

# Classify one line of Pandoc's stream.
#
# A record is a `[LEVEL] …` line; the lines indented beneath it are its
# continuation. The dumps that make --verbose unusable are always INFO
# continuations, so dropping those is structural — no message text is matched to
# recognize the noise.
#
# The flush-left case resets the scope, and that is what protects our own
# output. A Lua error prints flush-left, then tab-indented detail and a
# `stack traceback:` block, all while Pandoc's last record is still an INFO
# `Running filter …`. Without the reset the traceback body would be read as that
# record's continuation and dropped rather than held. The LaTeX error tail needs
# no reset — it is flush-left throughout, so the branch below holds it either
# way.
#
# A blank line keeps the current scope instead of resetting it: it is never a
# new thought, and treating it as flush-left would reopen a suppressed dump.
#
# A flush-left line is sorted by its shape, as the header lays out: a WARN
# streams, as does a finding from a phase's tool; any other ERROR is held to
# follow the `✗`; anything else is held as prose, its continuation with it. Any
# record or diagnostic after held prose releases it first.
_progress_line() {
  local line="$1"
  case "${line}" in
    '[INFO] '*)
      _progress_release _progress_failure
      _progress_release
      _progress_scope=drop
      ((_progress_pandoc)) && _progress_info "${line#'[INFO] '}"
      ;;
    '[WARNING] '*)
      _progress_release _progress_failure
      _progress_release
      _progress_scope=pass
      _progress_pass "WARN: ${line#'[WARNING] '}"
      ;;
    '[ERROR] '*)
      # Pandoc's, so held as foreign prose for the caller to quote — it carries
      # none of a Keystone ERROR's guidance.
      _progress_release _progress_failure
      _progress_release
      _progress_scope=hold
      _progress_continue "ERROR: ${line#'[ERROR] '}"
      ;;
    '' | [[:space:]]*)
      _progress_continue "${line}"
      ;;
    *)
      _progress_scope=hold
      if [[ "${line}" =~ ^(.+:[0-9]+:[0-9]+:\ )?(WARN|ERROR):\  ]]; then
        _progress_scope=pass
        if [[ "${BASH_REMATCH[2]}" == ERROR ]] && { ((_progress_pandoc)) || [[ -z "${BASH_REMATCH[1]}" ]]; }; then
          _progress_scope=fail
        fi
        _progress_release
      fi
      # Held ERROR lines that anything but another one follows were no run's
      # last word.
      [[ "${_progress_scope}" == fail ]] || _progress_release _progress_failure
      _progress_continue "${line}"
      ;;
  esac
  return 0
}

# Send a line where the current scope says.
_progress_continue() {
  case "${_progress_scope}" in
    pass) _progress_pass "$1" ;;
    hold) _progress_held+=("$1") ;;
    fail) _progress_failure+=("$1") ;;
  esac
}

# _progress_release [array] — print held lines, the prose by default, and
# empty the array they were held in.
_progress_release() {
  local -n lines="${1:-_progress_held}"
  local held
  for held in "${lines[@]}"; do
    _progress_pass "${held}"
  done
  lines=()
}

# progress_render <mode> [phase-label] — filter a command's stream on stdin.
#
# With a phase label the whole run is one stage and Pandoc's own records are
# ignored: a tool reporting no stages of its own still gets one.
progress_render() {
  local mode="$1"
  local phase="${2:-}"

  _progress_reset
  [[ "${mode}" == off ]] && _progress_report=0
  [[ "${mode}" == styled ]] && _progress_styled=1
  if [[ -n "${phase}" ]]; then
    _progress_pandoc=0
    _progress_stage_begin "${phase}"
  elif ((_progress_reads)); then
    _progress_stage_begin "${PROGRESS_READ_LABEL}"
  fi

  local line rc partial=""
  while true; do
    rc=0
    if ((_progress_styled)); then
      IFS= read -r -t 1 line || rc=$?
    else
      IFS= read -r line || rc=$?
    fi

    # read reports a timeout above 128 and end-of-input at 1. A timeout is the
    # heartbeat: nothing arrived this second, so redraw the clock. Whatever did
    # arrive is kept — read hands back the partial line on timeout, and dropping
    # it loses the head of any line that straddles a tick. A lost head is worse
    # than a truncation: `[WARNING] ` going missing reclassifies the remainder,
    # and a remainder starting with whitespace is then swallowed outright.
    if ((rc > 128)); then
      partial+="${line}"
      _progress_tick
      continue
    fi

    # rc 0 is a whole line, which may legitimately be empty; anything else is
    # end-of-input, carrying a final line only if it lacked a trailing newline.
    if ((rc == 0)); then
      _progress_line "${partial}${line}"
      partial=""
    else
      [[ -n "${partial}${line}" ]] && _progress_line "${partial}${line}"
      break
    fi
  done

}

# progress_finish <exit-status> — settle what the stream left open.
#
# Typesetting passes, phases and gaps are never announced as complete, so one
# stage is still open at end-of-input. The stream cannot say whether it finished
# or died in the attempt; the command's exit status can. Hence the split from
# rendering: a failed build marks that stage `✗` rather than reporting it
# complete, and only a failed one has an ERROR line to quote the held prose.
progress_finish() {
  local status="$1"

  # A clean run's held lines came from the stage still open, so they go out
  # before that stage settles. A fast one then joins the folded group, which
  # stays pending for the next stage that earns a line, or progress_flush.
  if ((status == 0)); then
    _progress_release
    _progress_release _progress_failure
    _progress_stage_end
    _progress_clear
    return 0
  fi

  _progress_fold_flush
  if [[ -n "${_progress_stage}" ]]; then
    local seconds
    seconds=$(_progress_span "${_progress_start}")
    _progress_settled "✗" "${_progress_stage}" "${seconds}"
    _progress_stage=""
    _progress_gap=0
  fi
  _progress_clear

  if ((${#_progress_failure[@]})); then
    _progress_reported=1
    _progress_release _progress_failure
  fi

  # A blank tail would quote as empty bars.
  while ((${#_progress_held[@]})) && [[ "${_progress_held[-1]}" =~ ^[[:space:]]*$ ]]; do
    unset '_progress_held[-1]'
  done
  if ((${#_progress_held[@]})); then
    printf -v PROGRESS_REASON '%s\n' "${_progress_held[@]}"
    PROGRESS_REASON="${PROGRESS_REASON%$'\n'}"
  fi
  _progress_held=()
}

# ── Invocation ────────────────────────────────────────────────────────

# Run a command with its stderr rendered, returning the command's own status.
# With relay set, its stdout joins the rendered stream too.
#
# A FIFO rather than a pipeline, for three reasons: `wait` yields the command's
# own status directly, the command's stdout stays the caller's unless relayed,
# and the renderer reaching end-of-input means the writer has closed — so there
# is no race between the last rendered line and the caller's next output.
_progress_piped() {
  local phase="$1"
  local relay="$2"
  shift 2

  local fifo pid rc=0
  # File-scope rather than local so the trap can name it: a trap body expands
  # when it fires, by which point a local of this function is gone — and under
  # `set -u`, naming a gone local aborts the build instead of cleaning up.
  # Trapped at all because an interrupted build never reaches the removal below
  # and would strand a FIFO per Pandoc run. A signal's trap stops the command
  # and exits too: one that only cleaned up would swallow it. A terminal's
  # Ctrl-C reaches the whole process group, but a signal sent to the shell
  # alone never reaches a command started in the background, and the build
  # would carry on.
  _progress_fifo=$(mktemp -d /tmp/keystone-progress.XXXXXX)
  _progress_pid=""
  trap 'rm -rf "${_progress_fifo}"' RETURN
  trap '_progress_interrupt 130' INT
  trap '_progress_interrupt 143' TERM
  fifo="${_progress_fifo}/stream"
  mkfifo "${fifo}"

  if ((relay)); then
    "$@" > "${fifo}" 2>&1 &
  else
    "$@" 2> "${fifo}" &
  fi
  pid=$!
  _progress_pid="${pid}"
  progress_render "${PROGRESS_MODE}" "${phase}" < "${fifo}"
  wait "${pid}" || rc=$?
  trap - INT TERM
  progress_finish "${rc}"

  return "${rc}"
}

# Every run starts here. The outcome is cleared ahead of the verbose bypass,
# which never reaches _progress_reset; so are the edges, which only
# progress_pandoc sets.
_progress_enter() {
  progress_resolve_mode
  PROGRESS_REASON=""
  _progress_reported=0
  _progress_reads=1
  _progress_writes=1
}

# progress_fail <callout...> — see the header.
progress_fail() {
  ((_progress_reported)) && exit 1
  fail "$@" --verbatim "${PROGRESS_REASON}"
}

# progress_flush — settle the folded stages still pending; see the header.
progress_flush() {
  if ((_progress_slow)); then
    _progress_fold=0
    _progress_folded=0
  else
    _progress_fold_flush
  fi
}

# progress_ok <artifact> <total> — the line a finished build ends on, with the
# time it took as progress_duration gives it.
progress_ok() {
  echo "OK: $1 ($2)"
}

# _progress_interrupt <status> — stop the running command, sweep, and exit.
_progress_interrupt() {
  [[ -z "${_progress_pid}" ]] || kill "${_progress_pid}" 2> /dev/null || true
  rm -rf "${_progress_fifo}"
  exit "$1"
}

# progress_pandoc [--no-read-stage] [--no-write-stage] <args...> — run Pandoc,
# reporting the stages it names; see the header for the flags.
progress_pandoc() {
  _progress_enter
  while true; do
    case "${1:-}" in
      --no-read-stage) _progress_reads=0 ;;
      --no-write-stage) _progress_writes=0 ;;
      *) break ;;
    esac
    shift
  done

  # off leaves Pandoc at its default verbosity, where it logs no INFO at all —
  # so the stage rules simply never fire, and only the relabel remains.
  local -a opts=()
  [[ "${PROGRESS_MODE}" == off ]] || opts=(--verbose)

  if [[ "${PROGRESS_MODE}" == verbose ]]; then
    pandoc "$@" "${opts[@]}"
    return
  fi
  _progress_piped "" 1 pandoc "$@" "${opts[@]}"
}

# progress_phase <label> <cmd...> — run a command as one opaque stage.
progress_phase() {
  _progress_opaque 0 "$@"
}

# progress_relay <label> <cmd...> — progress_phase for a tool that writes to
# stdout what the author should see, which then joins Pandoc's own.
progress_relay() {
  _progress_opaque 1 "$@"
}

_progress_opaque() {
  local relay="$1"
  local label="$2"
  shift 2
  _progress_enter

  # Verbose renders nothing, but a relayed tool's diagnostics still belong on
  # the stream the others use.
  if [[ "${PROGRESS_MODE}" == verbose ]]; then
    if ((relay)); then
      "$@" >&2
    else
      "$@"
    fi
    return
  fi
  _progress_piped "${label}" "${relay}" "$@"
}
