# devkitd in Docker, with example plugins

A devkitd you can start with one command and try flows against, with **no
model and no side effects**. It is for developing the things around devkitd
(flowspec-devkitd, the platform), not for running real work.

**These are examples, not your scripts.** Real devkitd plugins and scripts are
yours to write (or to install); the container never runs them. It has no Docker
socket and no host paths, so a tool can only do what its example script does.

## What is in it

| Plugin | What it does |
|---|---|
| `agent-run` (mock, default) | Answers `MOCK_AGENT_RESPONSE` (default `ok`), or fails. No model. |
| `agent-run` (free) | Runs `opencode` or `pi` on a free model, inside the container. |
| `containers-start`, `containers-down`, `workbench-start`, `workbench-down`, `create-feature`, `clean-feature` | `echo-tool.sh`: prints its arguments and ends. Can fail or wait. |

The tool names are the ones flowspec-devkitd flows use (`executor.cli_tool` is
`agent-run`), so a flow runs unchanged against this devkitd.

`agent-run` has the real contract: it prints the response and then the run
directory as the **last** stdout line, writes `prompt.md`, `stream.jsonl`,
`response.md` and `meta.json` there, and exits non-zero when the run failed.

## Start it

As a feature (the `.env.traefik.example` has the dev token and the settings):

```bash
create-feature.sh -g devaiflow -p devkitd -f feat-x
containers-start.sh -g devaiflow -p devkitd -f feat-x
```

Another container reaches it at `http://devkitd:9000/mcp` once `deps-link`
attaches it to that container's `deps` network (flowspec-devkitd declares
`DEPS=devkitd:devkitd`). Auth is `Authorization: Bearer $DEVKITD_MCP_TOKEN`.

## Make it behave

Edit the feature's `.env`, then restart it (`containers-start.sh ...`):

| Variable | Effect |
|---|---|
| `MOCK_AGENT_RESPONSE=...` | What the mock agent answers. |
| `MOCK_AGENT_FAIL=1` or `all` | Every agent step fails. |
| `MOCK_AGENT_FAIL=build,test` | Only those steps fail (by step id). |
| `MOCK_AGENT_DELAY=20` | Seconds before the agent answers: time to look at a running step. |
| `STUB_FAIL=1` or `all` | Every example tool fails. |
| `STUB_FAIL=containers-down,clean-feature` | Only those tools fail (by plugin name). |
| `STUB_DELAY=10` | Seconds each example tool waits. |

The scripts are mounted from `examples/scripts`, so editing them needs no
rebuild. The plugin JSONs are read at start.

## A real agent on a free model

```bash
# .env
COMPOSE_FILE=docker-compose.yml:docker-compose.free.yml:docker-compose.traefik.yml
AGENT_FREE_CLI=opencode          # or pi
AGENT_FREE_MODEL=<model slug>    # e.g. from `opencode models` / `pi --list-models`
```

then `containers-start.sh ... --build`. The agent runs as a plain process in the
container with `/data/workdir` as its directory. The flow's own `cli` and `model`
are ignored: they name stacks this container doesn't have.

If the model needs credentials, put a copy under `~/.config/devkitd/agent-seed`
(create the directory first): `opencode/config`, `opencode/data`, `pi`. It is
mounted read-only and copied in at start, so the agent's writes stay in the
container. Nothing from your real home is mounted.

Sessions are not supported: every run is fresh.

## Not covered

- Your real scripts against a fixture project, in a sandbox. Later.
- The file tools (`inbox-fetch`, `scope-list`, `scope-push`). Leave flowspec's
  `files:` unset, or it fails at start looking for them.
