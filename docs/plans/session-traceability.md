# Plan: traceability by session id

## Goal

Pick one session id anywhere in Grafana and see everything that session did
across all signals: Prometheus metrics, Loki events, Loki transcripts and, new,
Tempo traces. Give sessions readable names. Make every panel filter by session
and every session id clickable.

Reference: [Claude Code observability with OpenTelemetry](https://www.freecodecamp.org/news/claude-code-observability-with-opentelemetry/)
(freeCodeCamp). It enables the tracing beta, ships spans to Jaeger and
searches them by `session.id`. It notes two gaps: nothing maps a session id to
a name, and one session mixes many prompts so usage by session is coarse. This
plan closes the first gap from the transcripts and narrows the second with the
per-prompt ids the events and spans already carry.

## Current state

Verified against the running stack on 2026-09-08.

| Signal | Store | Session id | Other correlation ids present |
|---|---|---|---|
| Metrics | Prometheus | `session_id` label on all 8 `claude_code_*` metrics | none |
| Events | Loki `service_name="claude-code"` | `session_id` structured metadata | `prompt_id`, `request_id`, `client_request_id`, `message_uuid`, `tool_use_id`, `event_sequence` |
| Transcripts | Loki `service_name="claude-code-transcripts"` | `session_id` structured metadata | `request_id`, `record_uuid`, `parent_uuid`, `is_sidechain` |
| Traces | none | n/a | n/a |

The same UUID appears in all three stores for one `claude` run. The
dashboard's `$session` variable is a free-text box applied only to the eight
Conversations panels via `session_id =~ ".*$session.*"`. The 32 metrics and
events panels filter on `$user` only. No panel links to another by session.

Transcripts hold session titles that Alloy drops today:

```json
{"type":"ai-title","aiTitle":"Migrate project to TypeScript 7","sessionId":"2d188573-..."}
{"type":"custom-title","customTitle":"PRO-1836 2 - merchants creating ...","sessionId":"06c5bbd2-..."}
```

147 of 258 transcript files on this machine carry an `ai-title` record.

## Join keys

| Key | Metrics | Events | Transcripts | Spans | Meaning |
|---|---|---|---|---|---|
| `session_id` / `session.id` | label | metadata | metadata | attribute | one `claude` run |
| `prompt_id` | | metadata | | root span `claude_code.interaction` | one user prompt and everything done to answer it |
| `request_id` | | `api_request`, `assistant_response` | `assistant` record | `claude_code.llm_request` | one Anthropic API call |
| `message_uuid` / `record_uuid` | | `user_prompt`, `assistant_response` | every record | | one transcript turn |
| `tool_use_id` | | `tool_result`, `tool_decision` | inside `assistant` message content | `claude_code.tool` | one tool call |

Session id is the only key shared by all four. The others give finer joins
between pairs and are documented, not built into panels, in this plan.

## Decisions

| Decision | Choice |
|---|---|
| Trace backend | Grafana Tempo, not Jaeger. Native Grafana datasource, TraceQL, trace-to-logs links, single-binary local storage. |
| Traces opt-in | Traces need `CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1`. The stack runs without them; the Traces row shows "No data" until the user opts in. |
| `$session` variable | Query variable from Prometheus `label_values(claude_code_session_count_total{user_email=~"$user"}, session_id)`. Single-select, `includeAll`, `allValue: ".*"`, `allowCustomValue: true` so a pasted id from a transcript-only session still works. Replaces the textbox. |
| Match operator | `=~"$session"` everywhere. Exact match when one id is selected, `.*` for All. Drop the `.*$session.*` contains-match. |
| Scope of filter | Every panel in the dashboard, all four signals. |
| Session names | Index `ai-title` and `custom-title` transcript records in Alloy as `record_type` label values with a `session_title` structured metadata field. `custom-title` wins when both exist; the Session Index panel takes the latest record per session. |
| Navigation surface | A Session Index table at the top of the dashboard: id, title, user, project, first seen, cost, tokens. Clicking a row sets `$session`. |
| Cardinality | Keep `OTEL_METRICS_INCLUDE_SESSION_ID=true` (the default). One machine, tens of sessions a day. Document the flag for teams. |
| Trace-to-logs | Tempo datasource `tracesToLogsV2` maps span `session.id` to Loki `session_id` across both Loki streams. Loki datasource derived field on `session_id` opens the session's traces in Tempo. |
| Retention | Tempo `block_retention: 720h`, same as Loki. The image is Tempo 3.x, where retention sits under `backend_scheduler.provider.compaction.compaction`, not the removed `compactor` block. |
| Ports | Tempo HTTP 3200 published for the datasource and `make session`. Tempo OTLP gRPC stays internal; only the collector talks to it. |
| Backfill | Titles for existing transcripts land at ingest time because `ai-title` records carry no timestamp. The Session Index title query uses a fixed 30-day instant range, not `$__range`. |

## Steps

### 1. Alloy: keep session titles

In `alloy-config.alloy`:

1. Add `ai_title = "aiTitle"` and `custom_title = "customTitle"` to the first
   `stage.json` expressions.
2. Change the drop selector to
   `{record_type!~"user|assistant|system|ai-title|custom-title"}`.
3. Add a `stage.template` that fills `session_title` from `custom_title` if
   set, else `ai_title`:

   ```
   stage.template {
     source   = "session_title"
     template = "{{ if .custom_title }}{{ .custom_title }}{{ else }}{{ .ai_title }}{{ end }}"
   }
   ```

4. Add `session_title = "session_title"` to `stage.structured_metadata`.

Title records have no `cwd` and no `timestamp`. The `project` label is absent
on them, which `project=~".*"` still matches. `stage.timestamp` already has
`action_on_failure = "fudge"`, so they land at ingest time.

Update the README "What gets indexed" paragraph and table row.

### 2. Tempo service

Create `tempo-config.yaml`:

```yaml
server:
  http_listen_port: 3200

distributor:
  receivers:
    otlp:
      protocols:
        grpc:
          endpoint: 0.0.0.0:4317

storage:
  trace:
    backend: local
    local:
      path: /var/tempo/blocks
    wal:
      path: /var/tempo/wal

# Tempo 3 removed the top-level `compactor` block; retention lives here.
backend_scheduler:
  provider:
    compaction:
      compaction:
        block_retention: 720h

metrics_generator:
  storage:
    path: /var/tempo/generator/wal
```

Leave the metrics generator disabled in `overrides`. Span-derived RED metrics
duplicate what `claude_code.*` already reports.

Add to `docker-compose.yml`:

```yaml
  tempo:
    image: grafana/tempo:latest
    container_name: tempo
    user: root
    command: ["-config.file=/etc/tempo/tempo.yaml"]
    volumes:
      - ./tempo-config.yaml:/etc/tempo/tempo.yaml:ro
      - tempo-data:/var/tempo
    ports:
      - "3200:3200"
    restart: unless-stopped
    networks:
      - otel-network
```

Add `tempo-data:` under `volumes`. Add `tempo` to Grafana's `depends_on`.

### 3. Collector traces pipeline

In `collector-config.yaml`:

```yaml
exporters:
  otlp/tempo:
    endpoint: tempo:4317
    tls:
      insecure: true

service:
  pipelines:
    traces:
      receivers: [otlp]
      processors: [resource]
      exporters: [otlp/tempo]
```

Leave `debug` off the traces pipeline. Spans are noisier than metrics in the
collector log.

### 4. Grafana datasources

In `grafana-datasources.yml`:

1. Add `tempo` to `deleteDatasources`.
2. Add the datasource:

   ```yaml
     - name: tempo
       uid: tempo
       type: tempo
       access: proxy
       url: http://tempo:3200
       editable: false
       jsonData:
         tracesToLogsV2:
           datasourceUid: loki
           spanStartTimeShift: "-5m"
           spanEndTimeShift: "5m"
           tags:
             - key: session.id
               value: session_id
           filterByTraceID: false
           filterBySpanID: false
           customQuery: true
           query: '{service_name=~"claude-code|claude-code-transcripts"} | ${__tags}'
         nodeGraph:
           enabled: false
   ```

3. On the `loki` datasource add a derived field so any `session_id` value in
   a log line's details pane links to that session's traces:

   ```yaml
       jsonData:
         derivedFields:
           - name: traces
             matcherType: label
             matcherRegex: session_id
             datasourceUid: tempo
             query: '{ .session.id = "${__value.raw}" }'
   ```

Verify at implementation time whether Claude Code sets `session.id` as a
resource or span attribute. The unscoped `.session.id` matches either. If
Tempo's `${__tags}` renders the key unchanged, the custom query needs
`| session_id="${__span.tags['session.id']}"` instead.

### 5. Dashboard: session variable

In `claude-code-dashboard.json` replace the `session` textbox with:

```json
{
  "name": "session",
  "label": "Session",
  "type": "query",
  "datasource": { "type": "prometheus", "uid": "prometheus" },
  "query": { "query": "label_values(claude_code_session_count_total{user_email=~\"$user\"}, session_id)", "refId": "session" },
  "definition": "label_values(claude_code_session_count_total{user_email=~\"$user\"}, session_id)",
  "refresh": 2,
  "multi": false,
  "includeAll": true,
  "allValue": ".*",
  "allowCustomValue": true,
  "sort": 0,
  "current": { "selected": true, "text": "All", "value": "$__all" },
  "hide": 0
}
```

`refresh: 2` re-queries on time range change so the dropdown lists sessions
from the visible window.

### 6. Dashboard: filter every panel by session

Script it. 40 panels, three query shapes:

| Query shape | Replace | With |
|---|---|---|
| PromQL selector `{job="otel-collector", user_email=~"$user"` | that string | `{job="otel-collector", user_email=~"$user", session_id=~"$session"` |
| PromQL selector `{job="otel-collector"}` (Active Users panels) | leave unchanged | user counts across all sessions are the point of those panels |
| LogQL events `{service_name="claude-code"} \| user_email=~"$user"` | that string | `{service_name="claude-code"} \| user_email=~"$user" \| session_id=~"$session"` |
| LogQL transcripts `\| session_id =~ ".*$session.*"` | that string | `\| session_id=~"$session"` |

Sketch:

```python
import json, re
d = json.load(open("claude-code-dashboard.json"))
R = [
  ('{job="otel-collector", user_email=~"$user"', '{job="otel-collector", user_email=~"$user", session_id=~"$session"'),
  ('{service_name="claude-code"} | user_email=~"$user"', '{service_name="claude-code"} | user_email=~"$user" | session_id=~"$session"'),
  ('| session_id =~ ".*$session.*"', '| session_id=~"$session"'),
]
def walk(panels):
    for p in panels:
        for t in p.get("targets", []):
            for a, b in R:
                t["expr"] = t.get("expr", "").replace(a, b)
        walk(p.get("panels", []))
walk(d["panels"])
json.dump(d, open("claude-code-dashboard.json", "w"), indent=2)
```

Rename the "Session id contains" mention in the README Conversations bullet.

### 7. Dashboard: Session Index panel

New table panel at the top of the Overview row, full width, height 8.

Queries, all `instant`, `format: table`:

| Ref | Datasource | Query |
|---|---|---|
| A | prometheus | `sum by (session_id, user_email) (increase(claude_code_cost_usage_USD_total{job="otel-collector", user_email=~"$user"}[$__range]))` |
| B | prometheus | `sum by (session_id) (increase(claude_code_token_usage_tokens_total{job="otel-collector", user_email=~"$user"}[$__range]))` |
| C | prometheus | `min by (session_id) (timestamp(claude_code_session_count_total{job="otel-collector", user_email=~"$user"}))` |
| D | loki | `{service_name="claude-code-transcripts", record_type=~"ai-title\|custom-title"} \| session_id=~".+" \| line_format "{{.session_title}}"` with range 30d |

Transformations, in order: `extractFields` on D's labels to get `session_id`,
`joinByField` on `session_id` (outer join so untitled sessions stay), `organize`
to name and order columns: Session, Title, User, Project, First seen, Cost,
Tokens. Sort by First seen descending.

Data link on the Session column:

```json
{ "title": "Focus this session", "url": "/d/claude-code-obs?${__url_time_range}&var-user=${user}&var-project=${project}&var-session=${__data.fields.session_id}" }
```

`project` comes from the transcripts' `project` label. If the join with a
third store makes the transformation chain brittle, drop the Project column;
the `$project` filter still applies through the URL.

Add the same data link to the existing "Sessions by User" bar gauge is not
possible: that panel groups by `user_email`, not `session_id`. Leave it.

### 8. Dashboard: Traces row

New collapsed row "🧵 Traces" after Event Logs, two panels:

1. **Interactions** (table, tempo, TraceQL):

   ```
   { name = "claude_code.interaction" && .session.id =~ "$session" }
     | select(span.interaction.sequence, span.user_prompt_length, span.interaction.duration_ms)
   ```

   Clicking a trace id opens the trace view. Trace-to-logs from any span
   lands in the events and transcripts for that session via step 4.

2. **Trace search** (traces panel, tempo):

   ```
   { .session.id =~ "$session" }
   ```

   Limit 50, span limit 200.

With `$session` on All the regex is `.*`, which TraceQL accepts.

### 9. Makefile

- `setup-claude`: add the trace lines after the existing exports:

  ```
  export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1
  export OTEL_TRACES_EXPORTER=otlp
  ```

- `up` and `status`: print `Tempo: http://localhost:3200`.
- Add `logs-tempo`.
- Add `session`:

  ```make
  session: ## Show what every store holds for one session: make session ID=<uuid>
  	@test -n "$(ID)" || (echo "usage: make session ID=<session-uuid>"; exit 1)
  	@echo "Metrics (cost USD):     $$(curl -sG http://localhost:9091/api/v1/query --data-urlencode 'query=sum(claude_code_cost_usage_USD_total{session_id="$(ID)"})' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)')"
  	@echo "Events:                 $$(curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({service_name="claude-code"} | session_id="$(ID)" [90d]))' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)')"
  	@echo "Transcript records:     $$(curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({service_name="claude-code-transcripts"} | session_id="$(ID)" [90d]))' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)')"
  	@echo "Title:                  $$(curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query={service_name="claude-code-transcripts", record_type=~"ai-title|custom-title"} | session_id="$(ID)" | line_format "{{.session_title}}"' --data-urlencode 'limit=1' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["values"][0][1] if r else "(none)")')"
  	@echo "Traces:                 $$(curl -sG http://localhost:3200/api/search --data-urlencode 'q={ .session.id = "$(ID)" }' --data-urlencode 'limit=1000' | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("traces",[])))')"
  	@echo "Grafana: http://localhost:3001/d/claude-code-obs?var-session=$(ID)&from=now-30d&to=now"
  ```

### 10. README and CONTEXT.md

README:

- Architecture diagram: add `──spans──→ Tempo` from the collector.
- Components table: Tempo, port 3200.
- Persistence table: `tempo-data`.
- New section "🧵 Session Traceability": the Join keys table above, how to
  use the Session dropdown and Session Index, that titles come from
  transcripts, the two trace env vars, the trace-to-logs and logs-to-traces
  links, and `make session ID=...`.
- Conversations bullet: "Session id contains" text box becomes "Session"
  dropdown, and note it now scopes the whole dashboard.
- Advanced Configuration: add `CLAUDE_CODE_ENHANCED_TELEMETRY_BETA`,
  `OTEL_TRACES_EXPORTER`, `OTEL_TRACES_EXPORT_INTERVAL`,
  `OTEL_LOG_TOOL_DETAILS` (adds `file_path`, `full_command`, `skill_name`,
  `subagent_type` to tool spans).
- Note the article's caveat: span names and attributes are beta and may
  change.

CONTEXT.md Language additions:

- **Trace**: the tree of spans for one prompt. Root span is
  `claude_code.interaction`. Avoid: request, transaction.
- **Interaction**: one user prompt and everything done to answer it.
  Identified by `prompt_id` in events and the root span in traces. Avoid:
  turn (that is one transcript record), prompt.
- **Session title**: the `ai-title` or `custom-title` a transcript carries.
  Avoid: session name, summary.

### 11. Verification

```sh
make validate-config
make up
docker compose logs tempo | grep -i ready

# Traces flowing (after running claude with the two extra env vars)
curl -s 'http://localhost:3200/api/search?q=%7B%20name%20%3D%20%22claude_code.interaction%22%20%7D&limit=5' | python3 -m json.tool

# Titles indexed
curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum by (record_type) (count_over_time({service_name="claude-code-transcripts", record_type=~"ai-title|custom-title"}[30d]))'

# One session, all stores
make session ID=$(curl -sG http://localhost:9091/api/v1/query --data-urlencode 'query=topk(1, claude_code_session_count_total)' | python3 -c 'import json,sys; print(json.load(sys.stdin)["data"]["result"][0]["metric"]["session_id"])')
```

In Grafana:

1. Session Index lists sessions with titles for those that have one.
2. Click a session. Every stat, bar gauge and log panel narrows to it. Active
   Sessions reads 1.
3. Traces row shows that session's interactions. Open one, click the logs
   icon on a span, land in Loki filtered to the session.
4. Open Full Conversation Stream, expand a record, click the `session_id`
   derived-field link, land in Tempo with the session's traces.
5. Paste an id from a transcript-only session into the Session dropdown.
   Conversations panels populate, metrics panels read 0.

## Out of scope

- Per-prompt drill-down panels joining `prompt_id` across events and spans.
  Documented in the join keys table; build on request.
- Linking transcripts to spans by `request_id`. Tempo has no equivalent of a
  Loki derived field on a span attribute pointing at Loki by a different key.
- Telemetry Stats session views. Its per-session page has no stable URL to
  link to.
- Alerting on session cost.
- Naming sessions from the first user prompt when no `ai-title` exists.

## Risks

- **Tracing is beta.** Span names and attributes may change. The TraceQL
  queries use one span name and two attribute names; check them on each
  Claude Code upgrade.
- **`session.id` attribute scope** on spans is unverified. Step 4 covers both
  cases with the unscoped selector. The trace-to-logs tag mapping may need the
  `${__span.tags[...]}` form.
- **Session Index join** across Prometheus and Loki relies on Grafana
  transformations. If `extractFields` does not expose structured metadata as
  fields on Grafana OSS latest, add a `| label_format session_id=session_id`
  step to query D so it appears as a label.
- **Title timestamps.** Backlog titles land at ingest time. The 30-day fixed
  range in query D hides titles older than that after a re-ingest. Acceptable
  for one machine.
- **Dropdown size.** After a month the Prometheus session list runs to
  hundreds of ids. `refresh: 2` limits it to the visible time range, and
  `allowCustomValue` covers pasted ids outside it.
- **Existing dashboards.** Users who saved a copy keep the old textbox
  variable. The provisioned dashboard is read-only, so `make restart` picks
  up the new one.
