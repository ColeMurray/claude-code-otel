# Changelog

## 2026-02-24

### Added
- `start.sh` script to:
  - check Docker CLI availability
  - show an English message if Docker Desktop is not running
  - run `make up`
  - export Claude Code telemetry variables
  - launch `claude`
- `scripts/docker-compose.sh` wrapper that detects missing `docker-credential-desktop` and uses a local fallback `DOCKER_CONFIG`.

### Changed
- `Makefile` now routes Docker Compose commands through `./scripts/docker-compose.sh` via `DOCKER_COMPOSE := ./scripts/docker-compose.sh`.
- `.gitignore` now ignores `.docker-local/` to avoid committing local Docker fallback config.

### Notes
- Root issue fixed: `docker compose` failed with:
  `error getting credentials - err: exec: "docker-credential-desktop": executable file not found in $PATH`.
- Current remaining startup risk is transient network/image pull errors (e.g. Docker Hub `504 Gateway Time-out`), unrelated to credential helper configuration.
