#!/usr/bin/env bash
set -euo pipefail

SCRIPT_PATH="$0"
HOOK_DIR="$(CDPATH= cd -- "$(dirname -- "$SCRIPT_PATH")" && pwd)"
PROJECT_DIR="${CLAUDE_PROJECT_DIR:-$(CDPATH= cd -- "$HOOK_DIR/../.." && pwd)}"
CONFIG="$PROJECT_DIR/.claude/harness.config.json"
input="$(cat)"

subagent="$(printf '%s' "$input" | jq -r '.tool_input.subagent_type // empty')"
[[ -z "$subagent" ]] && exit 0
[[ -f "$CONFIG" ]] || exit 0

backend="$(jq -r --arg agent "$subagent" '.agents[$agent].backend // "internal"' "$CONFIG")"
[[ "$backend" == "internal" ]] && exit 0

reason="$(jq -r --arg agent "$subagent" '.agents[$agent].reason // "이 에이전트는 외부 백엔드로 전환되었습니다."' "$CONFIG")"
jq -n --arg reason "$reason" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:$reason}}'
