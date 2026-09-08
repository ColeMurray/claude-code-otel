# Plan: run Telemetry Stats beside the observability stack

## Goal

Add [`@telemetry-dev/stats`](https://github.com/telemetry-dev/stats) as a fifth
service so its token and cost views sit next to the Grafana dashboard. Grafana
keeps everything stats cannot show: tool usage, API latency and errors, users,
commits and PRs, and conversation text.

## Decisions

| Decision | Choice |
|---|---|
| Topology | stats runs as a compose service reading the same transcript mount as Alloy. No fork, no OTLP or Loki input. |
| Agent scope | Claude Code only. Other agents on the host are out of scope. |
| Audience | One machine. stats shows the host's own usage. |
| Grafana | Unchanged. stats is additive. |
| Canonical cost | The OTel `claude_code.cost.usage` figure is the reported cost. stats' models.dev figure is the estimated cost. See CONTEXT.md. |
| Transcript path | One variable, `CLAUDE_TRANSCRIPTS_DIR`, mounted into both Alloy and stats. |
| Sync cadence | An in-container loop POSTs `/api/sync` every 60 seconds. |
| Persistence | Named volume `stats-data` via `TELEMETRY_STATS_DATA_DIR`. |
| Timezone | `TZ` compose variable, default `America/Toronto`, set before first start. |
| Project | Full working directory path in both tools. Alloy's `project` label changes from basename to full path. |
| Version | `@telemetry-dev/stats@0.1.5`, pinned, overridable by build arg. |
| Cross-links | Grafana dashboard link to stats. Makefile prints the stats URL. |
| Cost gap docs | README section. No ADR. |
| Label history | Accept the split. Records ingested before the change keep basename project labels. `make clean` re-ingests from scratch for anyone who wants one label set. |

## Steps

### 1. Image

Create `stats/Dockerfile`:

```dockerfile
FROM node:22-slim
ARG STATS_VERSION=0.1.5
RUN npm install -g @telemetry-dev/stats@${STATS_VERSION}
COPY entrypoint.sh /entrypoint.sh
EXPOSE 3847
ENTRYPOINT ["/entrypoint.sh"]
```

Verify during build that better-sqlite3 resolves a prebuilt binary on
linux/arm64 and linux/amd64. If it does not, add `python3 make g++` to the
image and let npm compile it.

Create `stats/entrypoint.sh`:

```sh
#!/bin/sh
set -eu
telemetry-stats --host 0.0.0.0 --port 3847 --no-open &
until curl -sf http://127.0.0.1:3847/api/health >/dev/null; do sleep 1; done
while sleep "${STATS_SYNC_INTERVAL:-60}"; do
  curl -sf -X POST http://127.0.0.1:3847/api/sync >/dev/null || true
done
```

`node:22-slim` lacks curl. Either install it or use `node -e "fetch(...)"`.
Decide at implementation time by image size.

### 2. Compose service

Add to `docker-compose.yml`:

```yaml
  stats:
    build:
      context: ./stats
      args:
        STATS_VERSION: ${STATS_VERSION:-0.1.5}
    container_name: stats
    environment:
      - TZ=${TZ:-America/Toronto}
      - TELEMETRY_STATS_DATA_DIR=/var/lib/telemetry-stats
      - STATS_SYNC_INTERVAL=60
    volumes:
      - ${CLAUDE_TRANSCRIPTS_DIR:-${HOME}/.claude/projects}:/root/.claude/projects:ro
      - stats-data:/var/lib/telemetry-stats
    ports:
      - "3847:3847"
    healthcheck:
      test: ["CMD", "node", "-e", "fetch('http://127.0.0.1:3847/api/health').then(r=>process.exit(r.ok?0:1),()=>process.exit(1))"]
      interval: 30s
    restart: unless-stopped
    networks:
      - otel-network
```

Add `stats-data:` under `volumes`.

The mount must land at `$HOME/.claude/projects` inside the container. The
Claude Code adapter in stats reads only `~/.claude/projects` and
`~/.claude/transcripts`. It ignores the configurable extra roots.

### 3. Alloy project label

In `alloy-config.alloy` replace the basename regex stage:

```
stage.regex {
  source     = "cwd"
  expression = "(?P<project>[^/]+)/?$"
}
```

with a stage that copies `cwd` into `project` unchanged:

```
stage.template {
  source   = "project"
  template = "{{ .cwd }}"
}
```

Keep `project` as a label. Cardinality is one value per working directory,
the same as before.

### 4. Grafana

In `claude-code-dashboard.json` add to `links`:

```json
{ "title": "Telemetry Stats (tokens & cost)", "type": "link", "url": "http://localhost:3847", "targetBlank": true, "icon": "external link" }
```

The `$project` variable is a regex match, so full paths with slashes work
without query changes. The variable dropdown becomes wider. Acceptable.

### 5. Makefile

- `up` and `status`: print `Stats: http://localhost:3847`.
- Add `logs-stats`.
- `transcripts`: append the stats sync status from `GET /api/sync`.

### 6. README

- Architecture diagram: add `──jsonl─→ Telemetry Stats (SQLite)` beside the Alloy line.
- Components table: add stats, port 3847.
- Persistence table: add `stats-data`.
- New section "Two cost figures": reported cost from OTel in Grafana,
  estimated cost from models.dev in stats, why they differ, which to trust.
- Note that the project label changed to a full path and that existing
  Loki records keep the old label until `make clean`.

### 7. Verification

```sh
make up
curl -sf localhost:3847/api/health
curl -s localhost:3847/api/sync          # lastRun.processed > 0 after ~1 min
curl -s 'localhost:3847/api/overview?range=all' | python3 -m json.tool
```

Compare stats' 24-hour token total with the Grafana "Total Tokens" stat over
the same range. stats reads every transcript, including sessions that ran
without telemetry enabled and subagent sidechains, so it shows more. Observed
on first run: stats 156.7M tokens and $106.56 estimated, Prometheus 124.9M
tokens and $92.74 reported, over the same 24 hours.

Confirm in Grafana Explore that new transcript records carry a full-path
`project` label:

```
sum by (project) (count_over_time({service_name="claude-code-transcripts"}[1h]))
```

## Out of scope

- Feeding stats from Loki or Prometheus. Requires a fork.
- Multi-machine or team usage in stats.
- Other agents.
- Removing cost panels from Grafana.

## Risks

- better-sqlite3 native build on arm64 Linux. Mitigation in step 1.
- stats is 0.1.x. An adapter version bump on upgrade re-parses every file.
  Pinning covers this until a deliberate upgrade.
- The timezone pins on first run. Changing `TZ` later requires deleting the
  `stats-data` volume or editing the setting through the stats UI.
