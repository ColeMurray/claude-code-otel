# Claude Code Observability Stack

[![GitHub](https://img.shields.io/badge/GitHub-ColeMurray%2Fclaude--code--otel-blue?logo=github)](https://github.com/ColeMurray/claude-code-otel)
[![License](https://img.shields.io/badge/License-MIT-green.svg)](LICENSE)
[![Docker](https://img.shields.io/badge/Docker-Ready-blue?logo=docker)](docker-compose.yml)

A comprehensive observability solution for monitoring Claude Code usage, performance, and costs. This setup implements the recommendations from the [Claude Code Observability Documentation](CLAUDE_OBSERVABILITY.md) to provide deep insights into AI-assisted development workflows.

## 📸 Dashboard Screenshots

### 💰 Cost & Usage Analysis
Track spending across different Claude models with detailed breakdowns of costs, API requests, and token usage patterns.

<img src="docs/images/cost-usage-analytics.png" alt="Cost & Usage Analysis Dashboard" width="800">

*Features: Model cost comparison, API request tracking, token usage breakdown by type*

### 📊 User Activity & Productivity 
Monitor development productivity with comprehensive session analytics, tool usage patterns, and code change metrics.

<img src="docs/images/user-activity.png" alt="User Activity & Productivity Dashboard" width="800">

*Features: Session tracking, tool performance metrics, code productivity insights*

## 🎯 Features

### 📊 **Comprehensive Monitoring**
- **Cost Analysis**: Track usage costs by model, user, and time periods
- **User Analytics**: Daily/Weekly/Monthly Active Users (DAU/WAU/MAU)
- **Tool Usage**: Monitor which Claude Code tools are used most frequently
- **Performance Metrics**: API latency, success rates, and bottleneck identification
- **Productivity Insights**: Lines of code changes, commits, and pull requests
- **Conversation Capture**: Full prompt, response, tool call and tool result text, searchable in Grafana
- **Token & Cost Dashboard**: [Telemetry Stats](https://github.com/telemetry-dev/stats) runs beside Grafana for per-model, per-project and per-session token views
- **Session Traceability**: pick one session and every panel narrows to it, across metrics, events, transcripts and traces. Sessions carry the title Claude Code gave them

### 📊 **Enhanced Analytics**
- **API Request Tracking**: Monitor actual request counts by model version
- **Token Efficiency**: Track cost-per-token across different models
- **Session Analytics**: Comprehensive session and productivity tracking
- **Real-time Monitoring**: Live dashboards with 30-second refresh rates

### 📈 **Rich Dashboards**
- **Executive Overview**: High-level KPIs and trends
- **Cost Management**: Detailed cost breakdowns and projections
- **Tool Performance**: Success rates and execution times
- **User Activity**: Productivity and engagement metrics
- **Error Analysis**: Comprehensive error tracking and investigation

## 🏗️ Architecture

```
Claude Code ──otlp──→ OpenTelemetry Collector ──→ Prometheus (metrics)
                                              ├─→ Loki (events)
                                              └─→ Tempo (traces, opt-in beta)
            ──jsonl─→ Grafana Alloy ─────────────→ Loki (conversations, session titles)
                                                      ↓
                                        Grafana (visualization & analysis)
            ──jsonl─→ Telemetry Stats ───────────→ SQLite → stats UI (tokens & cost)
```

Three paths feed the stack. OpenTelemetry carries **metrics, event metadata and spans**. Alloy tails the session transcripts Claude Code already writes to disk, which carry the **full text** of prompts, replies, tool inputs and tool results — see [Conversation Capture](#-conversation-capture). Telemetry Stats reads the same transcripts into its own database for a second, token-centric view — see [Telemetry Stats](#-telemetry-stats). The session id is the same in all of them — see [Session Traceability](#-session-traceability).

### Components

| Service | Purpose | Port | UI |
|---------|---------|------|----| 
| **OpenTelemetry Collector** | Metrics/events ingestion | 4317 (gRPC), 4318 (HTTP) | - |
| **Prometheus** | Metrics storage & querying | 9091 | http://localhost:9091 |
| **Loki** | Log & conversation storage | 3100 | - |
| **Tempo** | Trace storage | 3200 | - |
| **Grafana Alloy** | Transcript tailing → Loki | 12345 | http://localhost:12345 |
| **Grafana** | Dashboards & visualization | 3001 | http://localhost:3001 |
| **Telemetry Stats** | Token & cost dashboard | 3847 | http://localhost:3847 |

Grafana and Prometheus are published on **3001** and **9091** rather than their
defaults, so the stack does not collide with an app already using 3000 or 9090.
Inside the network they still listen on 3000 and 9090.

### Persistence

Each stateful service has a named volume, so `make down` and container upgrades keep
their data:

| Volume | Holds |
|---|---|
| `prometheus-data` | metric time series |
| `loki-data` | events, conversations, and the compactor's retention state |
| `tempo-data` | spans, 30-day retention |
| `alloy-data` | per-file read positions, so a restart resumes instead of re-ingesting |
| `grafana-data` | users, preferences, and manually saved dashboards |
| `stats-data` | Telemetry Stats' SQLite database, pinned timezone, and pricing cache |

`make clean` removes the volumes along with the containers, discarding all of it.

## 🚀 Quick Start

### 1. Start the Stack
```bash
# Start all services
make up

# Check status
make status
```

### 2. Configure Claude Code
```bash
# Enable telemetry
export CLAUDE_CODE_ENABLE_TELEMETRY=1

# Configure exporters
export OTEL_METRICS_EXPORTER=otlp
export OTEL_LOGS_EXPORTER=otlp
export OTEL_EXPORTER_OTLP_PROTOCOL=grpc
export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317

# Traces (beta): one trace per prompt, tagged with the session id
export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1
export OTEL_TRACES_EXPORTER=otlp

# For debugging (faster export intervals)
export OTEL_METRIC_EXPORT_INTERVAL=10000
export OTEL_LOGS_EXPORT_INTERVAL=5000

# Run Claude Code
claude
```

### 3. Access Dashboards
- **Grafana**: http://localhost:3001 (admin/admin)
- **Telemetry Stats**: http://localhost:3847
- **Prometheus**: http://localhost:9091

> 🖼️ **Visual Guide**: Check out the [Dashboard Screenshots](#-dashboard-screenshots) to see what your dashboards will look like!

## 📊 Available Metrics

Based on the [Claude Code Observability Documentation](CLAUDE_OBSERVABILITY.md), this stack monitors:

### Core Metrics
- `claude_code.session.count` - CLI sessions started
- `claude_code.lines_of_code.count` - Lines of code modified (added/removed)
- `claude_code.pull_request.count` - Pull requests created
- `claude_code.commit.count` - Git commits created
- `claude_code.cost.usage` - Cost of sessions by model
- `claude_code.token.usage` - Token usage (input/output/cache/creation)
- `claude_code.active_time.total` - Time spent actively working
- `claude_code.code_edit_tool.decision` - Tool permission decisions

### Event Data
- `claude_code.user_prompt` - User prompt submissions
- `claude_code.tool_result` - Tool execution results and timings
- `claude_code.api_request` - API requests with duration and tokens
- `claude_code.api_error` - API errors with status codes
- `claude_code.tool_decision` - Tool permission decisions

## 🔍 Usage Analysis

### Real-time Dashboard Analysis

Access comprehensive analytics through the Grafana dashboard at http://localhost:3001:

- **Cost Analysis**: Real-time cost tracking with model breakdowns
- **Request Monitoring**: API request counts and patterns by model
- **Token Efficiency**: Track token usage and cost-per-token metrics
- **Tool Performance**: Success rates and execution time analysis
- **Session Analytics**: User activity and productivity insights

### Key Metrics Available
- Total and per-model costs with trending
- API request counts independent of cost variations
- Token usage breakdown (input/output/cache/creation)
- Tool usage patterns and success rates
- Session activity and code productivity metrics

## 📊 Key Dashboard Features

> 💡 **See [Dashboard Screenshots](#-dashboard-screenshots) above for visual examples**

### 💰 Cost & Usage Analysis
- **Cost by Model**: Track spending across different Claude models
- **API Request Tracking**: Monitor actual request counts by model version  
- **Token Usage Breakdown**: Detailed analysis by token type (input/output/cache)

### 🔧 Tool Performance
- **Usage Patterns**: Most frequently used Claude Code tools
- **Success Rates**: Tool execution success percentages
- **Performance Metrics**: Average execution times and bottleneck identification

### ⚡ Real-time Monitoring
- **Live Metrics**: 30-second refresh rate for current activity
- **Session Tracking**: Active sessions and productivity metrics
- **Error Analysis**: API errors and troubleshooting information

## 📋 Dashboard Sections

The provisioned **Claude Code Observability** dashboard (`claude-code-dashboard.json`) refreshes every 30 seconds and has a **User** filter that scopes every panel to one or more users.

### 📊 Overview
- **Session Index**: one row per session with its title, user, project, first-seen time, cost, tokens and transcript records. Clicking a session id focuses every panel on it
- Active sessions, total cost, total tokens, lines of code changed
- API requests, active users (24h), active time, tool calls

### 💰 Cost & Usage Analysis
- Cost rate by model (USD/hour), total cost by model, cost per 1K tokens
- Token usage by type (input / output / cacheRead / cacheCreation)
- API request count by model

### 🔧 Tool Usage & Performance
- Tool calls over time, tool usage totals, tool success rate
- Average tool execution time
- Tool permission decisions (accept / reject, by source)

### ⚡ Performance & Errors
- API request duration by model (average and p95)
- API errors by status code, API error rate

### 📝 User Activity & Productivity
- Lines of code changed, commits and pull requests
- Daily / weekly / monthly active users
- Cost by user, sessions by user

### 🔍 Event Logs
- Tool execution events, API requests, API errors

### 🧵 Traces
- Interactions: one row per user prompt, from the `claude_code.interaction` root span
- Trace search for the selected session. Empty until tracing is enabled in Claude Code

### 💬 Conversations (full request & response)
- Record counts: total transcript records, assistant turns, user turns
- Transcript records by type over time
- User prompts and assistant responses as readable text
- Tool calls with their full argument payloads, and tool results
- Full conversation stream of raw records, with per-turn token counts in the log details pane
- Scoped by the **Project** and **Session** filters, which apply to the whole dashboard

### Data sources
- Metrics come from Prometheus scraping the collector. Prometheus keeps the collector's `job="claude-code"` label as `exported_job`; panels filter on `job="otel-collector"`.
- Events come from Loki. Claude Code event attributes (`tool_name`, `model`, `duration_ms`, `success`, ...) are stored as structured metadata, so LogQL filters them directly, for example `| event_name="tool_result" | success="true"`.
- Conversations come from Loki under `service_name="claude-code-transcripts"`, kept separate from the OTel event stream. The `project` label is the full working directory path, so two checkouts with the same directory name stay apart.
- Traces come from Tempo. Spans carry `session.id`; the Tempo datasource maps it to `session_id` so a span's logs button lands in that session's events and transcripts, and the Loki datasource links any `session_id` value back to the session's traces.
- Datasources are provisioned with fixed uids `prometheus`, `loki` and `tempo`, which the dashboard references. [grafana-datasources.yml](grafana-datasources.yml) deletes any earlier entries of those names first so the uids apply on an existing volume, marks both read-only, and no longer provisions an alertmanager datasource.

## 💬 Conversation Capture

Claude Code's OpenTelemetry output deliberately carries **no message content**. `claude_code.api_request` reports `model`, `cost_usd`, `duration_ms` and token counts; `claude_code.user_prompt` redacts the prompt unless you set `OTEL_LOG_USER_PROMPTS=1`; assistant replies are never emitted at all.

The content does exist on disk. Claude Code appends every turn to:

```
~/.claude/projects/<slugified-cwd>/<session-uuid>.jsonl
```

The **Alloy** service tails those files and ships them to the same Loki instance, so conversations sit beside the metrics and share a time axis.

### What gets indexed

Conversation records — `user`, `assistant`, `system` — and the two title records, `ai-title` and `custom-title`, which name a session. The rest of each file is session bookkeeping (`queue-operation`, `file-history-snapshot`, `pr-link`, ...) and is dropped in [alloy-config.alloy](alloy-config.alloy). Add `attachment` to the keep-list there to also index pasted file contents.

| Field | Where it lands | Use |
|---|---|---|
| `record_type` | label | `user` / `assistant` / `system` / `ai-title` / `custom-title` |
| `project` | label | full path of the record's `cwd` |
| `session_id`, `request_id`, `record_uuid`, `parent_uuid` | structured metadata | pick out one session or turn |
| `session_title` | structured metadata | the session's name, on title records only |
| `model`, `stop_reason` | structured metadata | filter by model |
| `input_tokens`, `output_tokens`, `cache_read_tokens`, `cache_creation_tokens` | structured metadata | per-turn usage from the record itself |
| `git_branch`, `cwd`, `cc_version` | structured metadata | correlate with a branch or CLI version |
| `is_sidechain` | structured metadata | separate subagent turns from the main thread |

Record timestamps are parsed from the file, not taken at ingest, so the existing backlog lands on the right dates. Loki's `reject_old_samples` is off in [loki-config.yaml](loki-config.yaml) to allow that.

### Querying

```logql
# Everything in one session
{service_name="claude-code-transcripts"} | session_id="c2405f53-..."

# Prompts only, rendered as plain text
{service_name="claude-code-transcripts", record_type="user"}
  | json t0="message.content[0].text" | t0 != "" | line_format "{{.t0}}"

# Every Bash invocation with its command
{service_name="claude-code-transcripts", record_type="assistant"}
  |= `"name":"Bash"`

# Turns from one model on one branch
{service_name="claude-code-transcripts", record_type="assistant"}
  | model="claude-opus-5" | git_branch="main"
```

`make transcripts` reports how many records are indexed; http://localhost:12345 shows Alloy's per-stage throughput.

The dashboard opens on `now-6h`. Because records keep their original timestamps, widen the time picker to see sessions from before today.

### ⚠️ Transcripts are not redacted

Everything Claude Code read into context is in these files, including file contents, `.env` values and API keys. Before enabling this, note:

- **Restrict access.** The stack ships with `admin/admin` and anonymous Loki. Do not expose either beyond localhost with transcripts indexed.
- **Set retention.** `retention_period` in [loki-config.yaml](loki-config.yaml) defaults to 720h (30 days).
- **Sizing.** Roughly 1–3 KB per record; large tool results dominate. Lines over 256 KB are truncated rather than dropped.
- **Opting out.** Remove the `alloy` service from [docker-compose.yml](docker-compose.yml). The metrics and event pipelines are unaffected.

Point Alloy elsewhere with `CLAUDE_TRANSCRIPTS_DIR`:

```bash
CLAUDE_TRANSCRIPTS_DIR=/path/to/projects make up
```

## 🧵 Session Traceability

A session is one run of `claude`. Claude Code assigns it a UUID and stamps that id on everything it emits, so one id pulls the same session out of every store:

| Store | Where the id lives |
|---|---|
| Prometheus | `session_id` label on every `claude_code_*` metric |
| Loki events | `session_id` structured metadata on every event |
| Loki transcripts | `session_id` structured metadata on every record; also the transcript filename |
| Tempo | `session.id` attribute on every span |

### In Grafana

The **Session** dropdown lists the sessions Prometheus saw in the current time range. Choosing one narrows every panel to it. Any other id can be typed or pasted in, which is how a session that ran without telemetry is found in its transcript.

The **Session Index** table at the top shows each session's title, user, project, first-seen time, cost, tokens and transcript record count. Clicking an id selects it. Titles come from the `ai-title` record Claude Code writes into the transcript once it has summarised the first exchange, or from `custom-title` when the user renamed the session. They are read by Alloy at ingest, so titles for sessions indexed before this feature exist only after a re-ingest (see [Upgrading from the basename project label](#upgrading-from-the-basename-project-label) for the procedure).

From a span in the **Traces** row, the logs button opens the session's events and transcripts in Loki. From any log line's details pane, the `traces` link next to `session_id` opens the session's spans in Tempo.

### Finer joins

Session id is the only key present in all four stores. Within a session, these ids join pairs of them:

| Key | Events | Transcripts | Spans | Meaning |
|---|---|---|---|---|
| `prompt_id` | all events | | root span `claude_code.interaction` | one user prompt and everything done to answer it |
| `request_id` | `api_request`, `assistant_response` | `assistant` record | `claude_code.llm_request` | one Anthropic API call |
| `message_uuid` / `record_uuid` | `user_prompt`, `assistant_response` | every record | | one transcript turn |
| `tool_use_id` | `tool_result`, `tool_decision` | inside `assistant` message content | `claude_code.tool` | one tool call |

```logql
# The transcript record behind one API request event
{service_name="claude-code-transcripts"} | request_id="req_011Cer..."

# Every event for one prompt
{service_name="claude-code"} | prompt_id="f5a3c1e2-..."
```

```traceql
# Every prompt in a session, with its length and wall-clock time
{ name = "claude_code.interaction" && .session.id = "471a99c2-..." }
  | select(span.interaction.sequence, span.user_prompt_length, span.interaction.duration_ms)
```

### Enabling traces

Tracing is a Claude Code beta. Add to the exports from [Configure Claude Code](#2-configure-claude-code):

```bash
export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1
export OTEL_TRACES_EXPORTER=otlp
```

Each prompt becomes one trace: a `claude_code.interaction` root with `claude_code.llm_request` and `claude_code.tool` children, subagent spans under the Agent tool. Spans carry token counts but no cost. `OTEL_LOG_TOOL_DETAILS=1` adds `file_path`, `full_command`, `skill_name` and `subagent_type` to tool spans. Span names and attributes may change while the beta lasts; the two dashboard queries above depend on them.

### From the terminal

```bash
make session ID=471a99c2-f58c-4c8f-9126-3c778366a566
```

prints the session's title and what each store holds for it, with a Grafana link that opens the dashboard focused on that session.

## 🧮 Telemetry Stats

[telemetry-dev/stats](https://github.com/telemetry-dev/stats) is a local dashboard for
token usage across AI coding agents. The stack runs it as the `stats` service so its
per-model, per-project and per-session views sit next to Grafana. It reads the same
transcript directory Alloy tails, syncs once at start and then every 60 seconds, and keeps
its SQLite database in the `stats-data` volume.

Grafana keeps everything Telemetry Stats has no data model for: tool usage, API latency and
errors, users, commits and pull requests, and conversation text.

### Two cost figures

The two dashboards show different dollar totals by design.

| Dashboard | Figure | Source |
|---|---|---|
| Grafana | **Reported cost** | `claude_code.cost.usage`, computed by Claude Code and exported over OpenTelemetry |
| Telemetry Stats | **Estimated cost** | Token counts priced against the [models.dev](https://models.dev) catalog, because most transcript records carry no `costUSD` field |

When they disagree, the reported cost is the one to trust. Telemetry Stats marks its figure
"estimated" and never mixes the two.

Token totals differ too. Telemetry Stats reads every transcript on disk, including sessions
that ran before the stack existed or without `CLAUDE_CODE_ENABLE_TELEMETRY` set, and
subagent sidechains. Prometheus only holds what Claude Code exported while the stack was
running. Expect Telemetry Stats to show more.

### Configuration

| Variable | Default | Purpose |
|---|---|---|
| `CLAUDE_TRANSCRIPTS_DIR` | `~/.claude/projects` | Transcript directory, shared with Alloy |
| `TZ` | `America/Toronto` | Day boundaries in Telemetry Stats. Pinned on first start; change it by removing the `stats-data` volume or in the stats Settings page |
| `STATS_VERSION` | `0.1.5` | npm version baked into the image at `docker compose build stats` |

The image installs the published npm package on `node:22-slim`. Nothing in the container
sends data anywhere; the stats UI binds to the compose network only and is published on 3847.

### Upgrading from the basename `project` label

Earlier versions labelled transcript records with the directory basename. Records already in
Loki keep that label until the 30-day retention drops them, so the project dropdown shows both
forms for a while. To re-ingest everything under the new label, stop the stack, remove the
`loki-data` and `alloy-data` volumes, and start it again. Prometheus history is unaffected.

## 🔧 Advanced Configuration

### Environment Variables

Key configuration options (see [CLAUDE_OBSERVABILITY.md](CLAUDE_OBSERVABILITY.md) for complete reference):

```bash
# Core telemetry
CLAUDE_CODE_ENABLE_TELEMETRY=1

# Exporter configuration
OTEL_METRICS_EXPORTER=otlp,prometheus    # Multiple exporters
OTEL_LOGS_EXPORTER=otlp

# Protocol and endpoints
OTEL_EXPORTER_OTLP_PROTOCOL=grpc
OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317
OTEL_EXPORTER_OTLP_HEADERS="Authorization=Bearer token"

# Export intervals
OTEL_METRIC_EXPORT_INTERVAL=60000        # 1 minute (production)
OTEL_LOGS_EXPORT_INTERVAL=5000           # 5 seconds

# Traces (beta)
CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1     # Required for spans
OTEL_TRACES_EXPORTER=otlp
OTEL_TRACES_EXPORT_INTERVAL=5000          # 5 seconds
OTEL_LOG_TOOL_DETAILS=1                   # file paths, commands, skill and subagent names on tool spans

# Privacy controls
OTEL_LOG_USER_PROMPTS=1                   # Enable prompt content logging

# Cardinality control
OTEL_METRICS_INCLUDE_SESSION_ID=true
OTEL_METRICS_INCLUDE_VERSION=false
OTEL_METRICS_INCLUDE_ACCOUNT_UUID=true
```

### Collector Configuration

The OpenTelemetry collector is configured with:
- **Processors**: Resource enrichment and event filtering
- **Multiple Pipelines**: Separate routing for metrics, events and traces
- **Metric Relabeling**: Cardinality control for better performance

### Backend Considerations

Following the documentation recommendations:

- **Metrics Backend**: Prometheus (time series) + optional columnar stores
- **Events Backend**: Loki (log aggregation) with JSON parsing
- **Traces Backend**: Tempo (local blocks) with trace-to-logs into Loki
- **Cardinality Management**: Configurable attribute inclusion
- **Retention**: Configure based on your analysis needs

## 🛠️ Management Commands

```bash
# Stack management
make up                    # Start all services
make down                  # Stop all services  
make restart              # Restart services
make clean                # Clean up containers and volumes

# Monitoring
make logs                 # View all logs
make logs-collector       # View collector logs only
make logs-prometheus      # View Prometheus logs only
make logs-grafana         # View Grafana logs only
make logs-loki            # View Loki logs only
make logs-alloy           # View transcript shipper logs
make logs-stats           # View Telemetry Stats logs
make logs-tempo           # View Tempo logs
make status               # Show service status
make transcripts          # Show transcript ingestion and stats sync counts
make session ID=<uuid>    # Show one session across every store

# Validation
make validate-config     # Validate all configs
make setup-claude       # Show Claude Code setup instructions
```

## 🎯 Use Cases

### For Engineering Teams
- **Cost Management**: Track AI assistance costs by team/project
- **Productivity Measurement**: Quantify development velocity improvements
- **Tool Adoption**: Understand which Claude Code features drive value
- **Performance Optimization**: Identify and resolve usage bottlenecks

### For Platform Teams
- **Capacity Planning**: Predict infrastructure needs based on usage growth
- **SLA Monitoring**: Track API performance and availability
- **Security**: Monitor unusual usage patterns
- **Resource Optimization**: Optimize token usage and reduce costs

### For Management
- **ROI Analysis**: Measure productivity gains from AI assistance
- **Usage Insights**: Understand adoption patterns across teams
- **Cost Control**: Monitor and optimize AI assistance spending
- **Strategic Planning**: Data-driven decisions on AI tool investments

## 🔒 Security & Privacy

- **User Privacy**: Prompt content logging is disabled by default
- **Data Isolation**: All data stays within your infrastructure
- **Access Control**: Configure Grafana authentication as needed
- **Audit Trail**: Complete logging of all tool usage and decisions

## 📚 Resources

- [Claude Code Observability Documentation](CLAUDE_OBSERVABILITY.md) - Complete reference
- [OpenTelemetry Documentation](https://opentelemetry.io/docs/) - OTel specification
- [Prometheus Documentation](https://prometheus.io/docs/) - Metrics and alerting
- [Grafana Documentation](https://grafana.com/docs/) - Dashboards and visualization
- [Loki Documentation](https://grafana.com/docs/loki/) - Log aggregation

## 🤝 Contributing

This observability stack implements the patterns and recommendations from the official Claude Code documentation. To contribute:

1. Follow the metric naming conventions in the documentation
2. Update dashboards to reflect new data sources and metrics
3. Test configurations before submitting changes
4. Ensure all sensitive information is excluded from commits
5. Update documentation for any new features or configuration changes

## 📄 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.

## 🙏 Acknowledgments

- Built following the [Claude Code Observability Documentation](CLAUDE_OBSERVABILITY.md)
- Uses OpenTelemetry standards for metrics and events
- Implements industry best practices for observability stack architecture 