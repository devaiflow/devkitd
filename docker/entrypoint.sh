#!/usr/bin/env bash
set -euo pipefail

# Builds devkitd's config from the environment, then starts it.
#
#   DEVKITD_MCP_TOKEN      required: the bind below is not loopback
#   DEVKITD_AGENT          mock | free         which agent-run plugin to load
#   DEVKITD_ALLOWED_HOSTS  extra Host names (comma list), e.g. the Traefik host
#   DEVKITD_APP_DIR        where the config and plugins are built (default /app)
#   DEVKITD_BIN            the binary (default /usr/local/bin/devkitd)
#
# examples/plugins/common/*.json are always loaded; examples/plugins/agent-<mode>
# provides agent-run. The plugin JSONs are read at start (restart to change them);
# the scripts they point to are read at every call.

APP="${DEVKITD_APP_DIR:-/app}"
EX="${DEVKITD_EXAMPLES_DIR:-$APP/examples}"
AGENT="${DEVKITD_AGENT:-mock}"

[[ -n "${DEVKITD_MCP_TOKEN:-}" ]] || { echo "DEVKITD_MCP_TOKEN is required (devkitd runs scripts; it must not listen unauthenticated)" >&2; exit 1; }
[[ "$AGENT" == "mock" || "$AGENT" == "free" ]] || { echo "DEVKITD_AGENT must be mock or free, got '$AGENT'" >&2; exit 1; }
[[ -d "$EX/plugins/agent-$AGENT" ]] || { echo "no $EX/plugins/agent-$AGENT" >&2; exit 1; }

if [[ "$AGENT" == "free" ]]; then
  cli="${AGENT_FREE_CLI:-opencode}"
  command -v "$cli" >/dev/null || { echo "DEVKITD_AGENT=free needs the image's free target (no $cli here): use docker-compose.free.yml" >&2; exit 1; }
  [[ -n "${AGENT_FREE_MODEL:-}" ]] || echo "warning: AGENT_FREE_MODEL is empty; every agent-run will fail" >&2
  # Optional credentials, copied (never used in place) so the CLIs can write their state.
  seed() { [[ -d "$1" ]] && { mkdir -p "$2" && cp -a "$1/." "$2/"; echo "seeded $2"; } || true; }
  seed /seed/opencode/config "$HOME/.config/opencode"
  seed /seed/opencode/data "$HOME/.local/share/opencode"
  seed /seed/pi "$HOME/.pi"
fi

rm -rf "$APP/plugins" && mkdir -p "$APP/plugins"
cp "$EX"/plugins/common/*.json "$APP/plugins/"
cp "$EX/plugins/agent-$AGENT/"*.json "$APP/plugins/"

mkdir -p "${AGENT_RUNS_DIR:-/data/runs}" "${AGENT_WORKDIR:-/data/workdir}"

hosts='"localhost", "127.0.0.1", "::1", "devkitd"'
IFS=',' read -ra extra <<<"${DEVKITD_ALLOWED_HOSTS:-}"
for h in "${extra[@]+"${extra[@]}"}"; do
  h="${h// /}"
  [[ -n "$h" ]] && hosts+=", \"$h\""
done

cat >"$APP/devkitd.toml" <<TOML
[server]
bind_address = "0.0.0.0:9000"
allowed_hosts = [${hosts}]

[paths]
plugins_dir = "$APP/plugins"
scripts_dir = "$EX/scripts"
TOML

echo "devkitd: agent=$AGENT, plugins: $(ls "$APP/plugins" | sed 's/\.json$//' | tr '\n' ' ')"
cd "$APP"
exec "${DEVKITD_BIN:-/usr/local/bin/devkitd}"
