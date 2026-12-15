#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# agent-run-mock.sh — a fake coding agent, for testing flows without a model
#
# Same contract as a real agent-run, minus the agent: it writes prompt.md,
# stream.jsonl, response.md and meta.json to a run directory, prints the
# response, then the run directory as the LAST stdout line (flowspec reads it
# to list the step's files), and exits non-zero when it is told to fail.
#
# Every argument devkitd passes is accepted; only --input, --step and
# --attempt are used.
#
# Environment (set in the devkitd feature's .env):
#   MOCK_AGENT_RESPONSE   what the "agent" answers            (default: ok)
#   MOCK_AGENT_FAIL       1 | true | all   fail every step
#                         step1,step2      fail only those steps
#   MOCK_AGENT_DELAY      seconds to wait first               (default: 0)
#   AGENT_RUNS_DIR        where run directories go            (default: /data/runs)
# =============================================================================

INPUT="" STEP="" ATTEMPT="1" CLI="mock"
while [[ $# -gt 0 ]]; do
  case "$1" in
  --input) INPUT="${2:-}"; shift 2 ;;
  --step) STEP="${2:-}"; shift 2 ;;
  --attempt) ATTEMPT="${2:-1}"; shift 2 ;;
  --cli) CLI="${2:-mock}"; shift 2 ;;
  --*) shift 2 ;; # accepted and ignored
  *) shift ;;
  esac
done

RESPONSE="${MOCK_AGENT_RESPONSE:-ok}"
FAIL="${MOCK_AGENT_FAIL:-}"
DELAY="${MOCK_AGENT_DELAY:-0}"
RUNS_DIR="${AGENT_RUNS_DIR:-/data/runs}"

label="${STEP:-adhoc}"
[[ "$label" =~ ^[a-zA-Z0-9_-]+$ ]] || label="step"
RUN_DIR="${RUNS_DIR}/$(date +%Y%m%d-%H%M%S)-${label}-mock-$$"
mkdir -p "$RUN_DIR"

should_fail() {
  case ",${FAIL// /}," in
  ,,) return 1 ;;
  ,1,|,true,|,all,) return 0 ;;
  *",${STEP},"*) [[ -n "$STEP" ]] ;;
  *) return 1 ;;
  esac
}

printf '%s\n' "$INPUT" >"$RUN_DIR/prompt.md"
echo "[agent-run-mock] step=${STEP:-?} attempt=${ATTEMPT} cli=${CLI}" >&2
[[ "$DELAY" != 0 ]] && sleep "$DELAY"

if should_fail; then
  msg="mock agent failure (MOCK_AGENT_FAIL=${FAIL})"
  printf '%s\n' "{\"type\":\"error\",\"message\":\"$msg\"}" >"$RUN_DIR/stream.jsonl"
  printf '{"cli":"mock","step":"%s","attempt":%s,"status":"failed","error":"%s"}\n' "$STEP" "$ATTEMPT" "$msg" >"$RUN_DIR/meta.json"
  echo "$msg" >&2
  echo "$RUN_DIR"
  exit 1
fi

{
  printf '%s\n' '{"type":"system","subtype":"init","model":"mock"}'
  jq -cn --arg t "$RESPONSE" '{type:"assistant",message:{content:[{type:"text",text:$t}]}}'
  printf '%s\n' '{"type":"result","is_error":false}'
} >"$RUN_DIR/stream.jsonl"
printf '%s\n' "$RESPONSE" >"$RUN_DIR/response.md"
printf '{"cli":"mock","step":"%s","attempt":%s,"status":"completed"}\n' "$STEP" "$ATTEMPT" >"$RUN_DIR/meta.json"

printf '%s\n' "$RESPONSE"
echo "$RUN_DIR"
