# Claude Code Observability

Collects what Claude Code does on a developer machine and shows it on dashboards. One stack, two views: Grafana for tools, errors, users and conversation text; Telemetry Stats for tokens and cost.

## Language

**Transcript**:
A JSONL file Claude Code writes under `~/.claude/projects/<encoded-cwd>/<session-id>.jsonl`, one record per turn, carrying the full text of the session.
_Avoid_: Log, history, conversation file

**Telemetry**:
The metrics and events Claude Code exports over OTLP. Contains counts, costs and durations, never message text.
_Avoid_: Logs, traces

**Reported cost**:
The dollar figure Claude Code itself computes and exports in telemetry. The canonical cost. When two dashboards disagree, this one is right.
_Avoid_: Actual cost, real cost

**Estimated cost**:
A dollar figure Telemetry Stats derives from token counts and the models.dev price catalog when a transcript record carries no cost. Shown as "estimated" and never combined with reported cost.
_Avoid_: Cost, price

**Session**:
One run of the `claude` command. Identified by the session id Claude Code assigns, the same in telemetry and in the transcript filename.
_Avoid_: Conversation, chat, run

**Project**:
The full absolute path of the working directory a session ran in. Two directories with the same basename under different parents are different projects.
_Avoid_: Repo, workspace, cwd (as a display name)

**Sync**:
A Telemetry Stats pass over the transcripts that inserts new usage records and skips unchanged files.
_Avoid_: Scan, import, refresh

**Trace**:
The tree of spans Claude Code emits for one prompt when the tracing beta is on. The root span is `claude_code.interaction`; stored in Tempo, tagged with the session id.
_Avoid_: Request, transaction

**Interaction**:
One user prompt and everything Claude Code did to answer it. Identified by `prompt_id` on events and by the root span of a trace.
_Avoid_: Turn (that is one transcript record), prompt (that is the text)

**Session title**:
The name Claude Code gives a session, from the transcript's `ai-title` record, or `custom-title` when the user renamed it.
_Avoid_: Session name, summary
