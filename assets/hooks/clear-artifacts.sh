#!/bin/sh
# artifacts 폴더 수동 초기화 (chain-log, improvement-log 제외)

SCRIPT_PATH="$0"
HOOK_DIR="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-}"
if [ -z "$PROJECT_DIR" ]; then
    PROJECT_DIR="$(CDPATH= cd -- "$HOOK_DIR/../.." && pwd)"
fi
ARTIFACT_DIR="${ARTIFACT_DIR:-$PROJECT_DIR/artifacts}"
if [ -d "$ARTIFACT_DIR" ]; then
    count=0
    for f in "$ARTIFACT_DIR"/*.md; do
        [ -f "$f" ] || continue
        name="$(basename "$f")"
        case "$name" in
            chain-log.md|improvement-log.md) continue ;;
        esac
        rm -f "$f" && count=$((count + 1))
    done
    [ "$count" -gt 0 ] && printf 'artifacts cleared (%d files)\n' "$count" >&2
fi

exit 0
