# syntax=docker/dockerfile:1.7
#
# devkitd, with the example plugins (examples/). Two targets:
#   runtime  (default)  the mock agent and the echo tools: no model, no host access
#   free                runtime + opencode and pi, for DEVKITD_AGENT=free
# Your own scripts are not part of this image: see examples/README.md.

FROM rust:1-slim-bookworm AS build
WORKDIR /src
COPY Cargo.toml Cargo.lock ./
COPY src ./src
RUN --mount=type=cache,target=/usr/local/cargo/registry \
    --mount=type=cache,target=/src/target \
    cargo build --release --locked && cp target/release/devkitd /devkitd

FROM debian:bookworm-slim AS runtime
RUN apt-get update \
 && apt-get install -y --no-install-recommends bash ca-certificates coreutils curl git jq \
 && rm -rf /var/lib/apt/lists/* \
 && useradd --create-home --uid 1000 --shell /bin/bash devkitd \
 && mkdir -p /app /data \
 && chown devkitd:devkitd /app /data
COPY --from=build /devkitd /usr/local/bin/devkitd
COPY --chown=devkitd:devkitd examples /app/examples
COPY docker/entrypoint.sh /usr/local/bin/devkitd-entrypoint
USER devkitd
WORKDIR /app
ENV AGENT_RUNS_DIR=/data/runs AGENT_WORKDIR=/data/workdir
VOLUME /data
EXPOSE 9000
ENTRYPOINT ["devkitd-entrypoint"]

FROM runtime AS free
# The same installers as the coding-agent image. One RUN per installer.
ENV PATH="/home/devkitd/.local/bin:/home/devkitd/.opencode/bin:${PATH}"
RUN curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path
RUN curl -fsSL https://pi.dev/install.sh | PI_CODING_AGENT_DIR="$HOME/.local/share/pi-install" bash
# Fail the build here, not at the first run, if an installer put nothing on PATH.
RUN set -e; for c in opencode pi; do printf '%-9s' "$c"; command -v "$c" >/dev/null || { echo MISSING; exit 1; }; "$c" --version 2>&1 | head -n1; done
