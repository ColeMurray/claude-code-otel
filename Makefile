# Claude Code Observability Stack
.PHONY: help up down logs restart clean validate-config transcripts logs-stats logs-tempo session

help: ## Show this help message
	@echo "Claude Code Observability Stack"
	@echo "================================"
	@echo ""
	@echo "Available commands:"
	@grep -E '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[36m%-20s\033[0m %s\n", $$1, $$2}'

up: ## Start the observability stack
	@echo "🚀 Starting Claude Code observability stack..."
	docker compose up -d
	@echo "✅ Stack started!"
	@echo "📊 Grafana: http://localhost:3001 (admin/admin)"
	@echo "🔍 Prometheus: http://localhost:9091"
	@echo "📄 Loki: http://localhost:3100"
	@echo "💬 Alloy (transcripts): http://localhost:12345"
	@echo "🧵 Tempo (traces): http://localhost:3200"
	@echo "🧮 Telemetry Stats (tokens & cost): http://localhost:3847"


down: ## Stop the observability stack
	@echo "🛑 Stopping Claude Code observability stack..."
	docker compose down
	@echo "✅ Stack stopped!"

restart: ## Restart the observability stack
	@echo "🔄 Restarting Claude Code observability stack..."
	docker compose restart
	@echo "✅ Stack restarted!"

logs: ## Show logs from all services
	docker compose logs -f

logs-collector: ## Show OpenTelemetry collector logs
	docker compose logs -f otel-collector

logs-prometheus: ## Show Prometheus logs
	docker compose logs -f prometheus

logs-grafana: ## Show Grafana logs
	docker compose logs -f grafana

logs-loki: ## Show Loki logs
	docker compose logs -f loki

logs-alloy: ## Show Alloy (transcript shipper) logs
	docker compose logs -f alloy

logs-stats: ## Show Telemetry Stats logs
	docker compose logs -f stats

logs-tempo: ## Show Tempo (trace store) logs
	docker compose logs -f tempo

session: ## Show what every store holds for one session: make session ID=<uuid>
	@test -n "$(ID)" || (echo "usage: make session ID=<session-uuid>"; exit 1)
	@echo "🧵 Session $(ID)"
	@echo "===================================="
	@echo "Title:              $$(curl -sG http://localhost:3100/loki/api/v1/query_range --data-urlencode 'query={service_name="claude-code-transcripts", record_type=~"ai-title|custom-title"} | session_id="$(ID)" | line_format "{{.session_title}}"' --data-urlencode 'limit=1' --data-urlencode "start=$$(($$(date +%s)-90*86400))000000000" | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["values"][0][1] if r else "(none)")' 2>/dev/null || echo "⚠️  Loki not reachable")"
	@echo "Metrics (cost USD): $$(curl -sG http://localhost:9091/api/v1/query --data-urlencode 'query=sum(claude_code_cost_usage_USD_total{session_id="$(ID)"})' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)' 2>/dev/null || echo "⚠️  Prometheus not reachable")"
	@echo "Events:             $$(curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({service_name="claude-code"} | session_id="$(ID)" [90d]))' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)' 2>/dev/null || echo "⚠️  Loki not reachable")"
	@echo "Transcript records: $$(curl -sG http://localhost:3100/loki/api/v1/query --data-urlencode 'query=sum(count_over_time({service_name="claude-code-transcripts"} | session_id="$(ID)" [90d]))' | python3 -c 'import json,sys; r=json.load(sys.stdin)["data"]["result"]; print(r[0]["value"][1] if r else 0)' 2>/dev/null || echo "⚠️  Loki not reachable")"
	@echo "Traces:             $$(curl -sG http://localhost:3200/api/search --data-urlencode 'q={ .session.id = "$(ID)" }' --data-urlencode 'limit=1000' --data-urlencode "start=$$(($$(date +%s)-30*86400))" --data-urlencode "end=$$(date +%s)" | python3 -c 'import json,sys; print(len(json.load(sys.stdin).get("traces") or []))' 2>/dev/null || echo "⚠️  Tempo not reachable")"
	@echo ""
	@echo "📊 Grafana: http://localhost:3001/d/claude-code-obs?var-session=$(ID)&from=now-30d&to=now"

transcripts: ## Show how many transcript records Loki has indexed
	@echo "💬 Claude Code Transcript Ingestion"
	@echo "===================================="
	@echo "Local transcript files:  $$(find $${CLAUDE_TRANSCRIPTS_DIR:-$$HOME/.claude/projects} -name '*.jsonl' 2>/dev/null | wc -l | tr -d ' ')"
	@echo ""
	@echo "Indexed records by type (last 90d):"
	@curl -sG 'http://localhost:3100/loki/api/v1/query' \
		--data-urlencode 'query=sum by (record_type) (count_over_time({service_name="claude-code-transcripts"}[90d]))' \
		| python3 -c 'import json,sys; r=json.load(sys.stdin).get("data",{}).get("result",[]); print("\n".join("  %-10s %s" % (m["metric"].get("record_type","?"), m["value"][1]) for m in r) or "  (nothing indexed yet)")' \
		2>/dev/null || echo "  ⚠️  Loki not reachable on :3100"
	@echo ""
	@echo "Telemetry Stats last sync:"
	@curl -sf 'http://localhost:3847/api/sync' \
		| python3 -c 'import json,sys; r=json.load(sys.stdin).get("lastRun") or {}; print("  processed %s files, %s unchanged, %s new events, %s warnings" % (r.get("processed","?"), r.get("skipped","?"), r.get("inserted","?"), r.get("warnings","?")) if r else "  (no sync yet)")' \
		2>/dev/null || echo "  ⚠️  Telemetry Stats not reachable on :3847"
	@echo ""
	@echo "🔍 Alloy pipeline UI: http://localhost:12345"
	@echo "🧮 Telemetry Stats:   http://localhost:3847"

clean: ## Clean up containers and volumes
	@echo "🧹 Cleaning up..."
	docker compose down -v
	docker system prune -f
	@echo "✅ Cleanup complete!"





validate-config: ## Validate all configuration files
	@echo "✅ Validating configurations..."
	@echo "📋 Checking docker compose.yml..."
	docker compose config > /dev/null && echo "✅ docker compose.yml is valid"
	@echo "📋 Checking collector-config.yaml..."
	@if command -v otelcol-contrib >/dev/null 2>&1; then \
		otelcol-contrib --config-validate --config=collector-config.yaml; \
	else \
		echo "ℹ️  Install otelcol-contrib to validate collector config"; \
	fi


status: ## Show stack status
	@echo "📊 Claude Code Observability Stack Status"
	@echo "==========================================="
	@docker compose ps
	@echo ""
	@echo "🌐 Service URLs:"
	@echo "  Grafana:      http://localhost:3001"
	@echo "  Prometheus:   http://localhost:9091"
	@echo "  Loki:         http://localhost:3100"

	@echo "  Collector:    http://localhost:4317 (gRPC), http://localhost:4318 (HTTP)"
	@echo "  Alloy:        http://localhost:12345"
	@echo "  Tempo:        http://localhost:3200"
	@echo "  Stats:        http://localhost:3847"

setup-claude: ## Display Claude Code telemetry setup instructions
	@echo "🤖 Claude Code Telemetry Setup"
	@echo "==============================="
	@echo ""
	@echo "To enable telemetry in Claude Code, set these environment variables:"
	@echo ""
	@echo "export CLAUDE_CODE_ENABLE_TELEMETRY=1"
	@echo "export OTEL_METRICS_EXPORTER=otlp"
	@echo "export OTEL_LOGS_EXPORTER=otlp"
	@echo "export OTEL_EXPORTER_OTLP_PROTOCOL=grpc"
	@echo "export OTEL_EXPORTER_OTLP_ENDPOINT=http://localhost:4317"
	@echo ""
	@echo "For traces (beta), one trace per prompt tagged with session.id:"
	@echo "export CLAUDE_CODE_ENHANCED_TELEMETRY_BETA=1"
	@echo "export OTEL_TRACES_EXPORTER=otlp"
	@echo ""
	@echo "For debugging (faster export intervals):"
	@echo "export OTEL_METRIC_EXPORT_INTERVAL=10000"
	@echo "export OTEL_LOGS_EXPORT_INTERVAL=5000"
	@echo ""
	@echo "Then run: claude"

demo-metrics: ## Generate demo metrics for testing
	@echo "🎯 This would generate demo metrics if Claude Code was running"
	@echo "💡 To see real metrics, ensure Claude Code is configured with telemetry enabled"
	@echo "📖 Run 'make setup-claude' for setup instructions" 