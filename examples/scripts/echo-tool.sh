#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# echo-tool.sh — a stand-in for a real tool: prints what it was asked and ends
#
# Every tool in examples/plugins/common is a symlink to this script; it reports
# the name it was started as. Use it to try hooks and actions without touching
# anything: the output shows the arguments devkitd resolved for the call.
#
# Environment:
#   STUB_FAIL    1 | all           every tool fails
#                tool1,tool2       only these tools fail (by plugin name)
#   STUB_DELAY   seconds to wait before finishing          (default: 0)
# =============================================================================

tool="$(basename "$0" .sh)"
echo "[$tool] started with: $*"
echo "[$tool] (example tool: nothing was done)" >&2

[[ "${STUB_DELAY:-0}" != 0 ]] && sleep "$STUB_DELAY"

fail="${STUB_FAIL:-}"
case ",${fail// /}," in
,,) ;;
,1,|,true,|,all,) echo "[$tool] failing on purpose (STUB_FAIL=${fail})" >&2; exit 1 ;;
*",${tool},"*) echo "[$tool] failing on purpose (STUB_FAIL=${fail})" >&2; exit 1 ;;
esac

echo "[$tool] done"
