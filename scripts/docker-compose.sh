#!/usr/bin/env sh
set -eu

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"
REPO_ROOT="$(CDPATH= cd -- "$SCRIPT_DIR/.." && pwd)"

if command -v docker-credential-desktop >/dev/null 2>&1; then
  exec docker compose "$@"
fi

DOCKER_CONFIG_DIR="${DOCKER_CONFIG:-$HOME/.docker}"
DOCKER_CONFIG_FILE="$DOCKER_CONFIG_DIR/config.json"

if [ -f "$DOCKER_CONFIG_FILE" ] && grep -Eq '"credsStore"[[:space:]]*:[[:space:]]*"desktop"' "$DOCKER_CONFIG_FILE"; then
  FALLBACK_DOCKER_CONFIG="${CLAUDE_OTEL_DOCKER_CONFIG:-$REPO_ROOT/.docker-local}"
  mkdir -p "$FALLBACK_DOCKER_CONFIG"

  # Keep user's Docker context/plugin setup, but remove the desktop creds helper.
  sed '/"credsStore"[[:space:]]*:/d' "$DOCKER_CONFIG_FILE" > "$FALLBACK_DOCKER_CONFIG/config.json"

  for shared_dir in cli-plugins contexts; do
    source_path="$DOCKER_CONFIG_DIR/$shared_dir"
    target_path="$FALLBACK_DOCKER_CONFIG/$shared_dir"
    if [ -e "$source_path" ] && [ ! -e "$target_path" ]; then
      ln -s "$source_path" "$target_path"
    fi
  done

  if [ ! -f "$FALLBACK_DOCKER_CONFIG/config.json" ]; then
    printf '{\n  "auths": {}\n}\n' > "$FALLBACK_DOCKER_CONFIG/config.json"
  fi

  printf '%s\n' "docker-credential-desktop not found. Using fallback DOCKER_CONFIG=$FALLBACK_DOCKER_CONFIG" >&2
  exec env DOCKER_CONFIG="$FALLBACK_DOCKER_CONFIG" docker compose "$@"
fi

exec docker compose "$@"
