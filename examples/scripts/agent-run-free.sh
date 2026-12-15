#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# agent-run-free.sh — a real coding agent on a free model, inside this container
#
# Runs opencode or pi as a plain process in the devkitd container (no Docker,
# no socket): the container is the sandbox. Same output contract as
# agent-run-mock.sh: prompt.md, stream.jsonl, response.md, meta.json in a run
# directory; the response, then the run directory as the LAST stdout line;
# non-zero exit when the run failed.
#
# The flow's cli/model do NOT apply here: they name stacks this container
# doesn't have. The CLI and model come from the environment:
#   AGENT_FREE_CLI     opencode | pi                    (default: opencode)
#   AGENT_FREE_MODEL   the model slug, e.g. opencode/<free-model>  (required)
#   AGENT_WORKDIR      the agent's working directory    (default: /data/workdir)
#   AGENT_RUNS_DIR     where run directories go         (default: /data/runs)
# Credentials, if the model needs any, are copied in by the entrypoint from the
# optional /seed mount (see examples/README.md).
#
# Not covered here: sessions (every run is fresh), effort levels, files.
# =============================================================================

INPUT="" STEP="" ATTEMPT="1" TIMEOUT="3600"
while [[ $# -gt 0 ]]; do
  case "$1" in
  --input) INPUT="${2:-}"; shift 2 ;;
  --step) STEP="${2:-}"; shift 2 ;;
  --attempt) ATTEMPT="${2:-1}"; shift 2 ;;
  --timeout)
    t="${2:-3600s}"
    case "$t" in
    *h) TIMEOUT=$((${t%h} * 3600)) ;;
    *m) TIMEOUT=$((${t%m} * 60)) ;;
    *s) TIMEOUT="${t%s}" ;;
    *) TIMEOUT="$t" ;;
    esac
    shift 2
    ;;
  --*) shift 2 ;;
  *) shift ;;
  esac
done

CLI="${AGENT_FREE_CLI:-opencode}"
MODEL="${AGENT_FREE_MODEL:-}"
WORKDIR="${AGENT_WORKDIR:-/data/workdir}"
RUNS_DIR="${AGENT_RUNS_DIR:-/data/runs}"

fail() {
  echo "[agent-run-free] $*" >&2
  [[ -n "${RUN_DIR:-}" ]] && {
    jq -cn --arg s "$STEP" --arg e "$*" '{cli:"free",step:$s,status:"failed",error:$e}' >"$RUN_DIR/meta.json"
    echo "$RUN_DIR"
  }
  exit 1
}

[[ "$CLI" == "opencode" || "$CLI" == "pi" ]] || fail "AGENT_FREE_CLI must be opencode or pi, got '$CLI'"
[[ -n "$MODEL" ]] || fail "AGENT_FREE_MODEL is not set"
command -v "$CLI" >/dev/null || fail "$CLI is not installed (this is the free image target; see examples/README.md)"

label="${STEP:-adhoc}"
[[ "$label" =~ ^[a-zA-Z0-9_-]+$ ]] || label="step"
RUN_DIR="${RUNS_DIR}/$(date +%Y%m%d-%H%M%S)-${label}-${CLI}-$$"
mkdir -p "$RUN_DIR" "$WORKDIR"
printf '%s\n' "$INPUT" >"$RUN_DIR/prompt.md"
echo "[agent-run-free] step=${STEP:-?} attempt=${ATTEMPT} cli=${CLI} model=${MODEL}" >&2

cd "$WORKDIR"
set +e
case "$CLI" in
opencode)
  # The leading newline keeps a prompt that starts with "---" from parsing as an option.
  timeout "$TIMEOUT" opencode run --standalone --model "$MODEL" --format json --auto "$(printf '\n%s' "$INPUT")" \
    >"$RUN_DIR/stream.jsonl" 2>"$RUN_DIR/stderr.log"
  ;;
pi)
  timeout "$TIMEOUT" pi --mode json --no-approve --model "$MODEL" \
    <"$RUN_DIR/prompt.md" >"$RUN_DIR/stream.jsonl" 2>"$RUN_DIR/stderr.log"
  ;;
esac
status=$?
set -e

# The streams carry one JSON event per line; skip anything that isn't.
events() { jq -R 'fromjson? // empty' "$RUN_DIR/stream.jsonl"; }
RESPONSE="" ERROR=""
case "$CLI" in
opencode)
  RESPONSE=$(events | jq -r 'select(.type=="text") | .part.text // empty')
  ERROR=$(events | jq -r 'select(.type=="error") | (.error.data.message // .error.message // .error.name // "opencode error")' | tail -n1)
  ;;
pi)
  RESPONSE=$(events | jq -rs '[.[] | select(.type=="agent_end")] | last // {} | [.messages[]? | select(.role=="assistant") | .content[]? | select(.type=="text") | .text] | join("\n")')
  ERROR=$(events | jq -rs '[.[] | select(.type=="agent_end")] | last // {} | [.messages[]? | select(.role=="assistant") | select(.stopReason=="error" or .stopReason=="aborted") | .errorMessage // "pi stopped"] | last // empty')
  ;;
esac

[[ $status -eq 124 ]] && fail "timed out after ${TIMEOUT}s"
[[ -n "$ERROR" ]] && fail "$CLI: $ERROR"
[[ $status -ne 0 ]] && fail "$CLI exited with status $status: $(tail -n3 "$RUN_DIR/stderr.log" | tr '\n' ' ')"
[[ -n "$RESPONSE" ]] || fail "$CLI produced no text response"

printf '%s\n' "$RESPONSE" >"$RUN_DIR/response.md"
jq -cn --arg s "$STEP" --argjson a "$ATTEMPT" --arg c "$CLI" --arg m "$MODEL" '{cli:$c,model:$m,step:$s,attempt:$a,status:"completed"}' >"$RUN_DIR/meta.json"
printf '%s\n' "$RESPONSE"
echo "$RUN_DIR"
