# Dev Harness - optional agent backend router (Windows)
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$raw = [Console]::In.ReadToEnd()
$data = $raw | ConvertFrom-Json
$subagent = $data.tool_input.subagent_type
if ([string]::IsNullOrEmpty($subagent)) {
    exit 0
}

$hookDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectDir = if ($env:CLAUDE_PROJECT_DIR) {
    $env:CLAUDE_PROJECT_DIR
} else {
    Split-Path -Parent (Split-Path -Parent $hookDir)
}
$configPath = Join-Path $projectDir ".claude\harness.config.json"
if (-not (Test-Path $configPath)) {
    exit 0
}

$config = Get-Content $configPath -Raw -Encoding UTF8 | ConvertFrom-Json
$agentConfig = $config.agents.$subagent
$backend = if ($null -ne $agentConfig -and $agentConfig.backend) {
    $agentConfig.backend
} else {
    "internal"
}
if ($backend -eq "internal") {
    exit 0
}

$reason = if ($agentConfig.reason) {
    $agentConfig.reason
} else {
    "이 에이전트는 외부 백엔드로 전환되었습니다."
}
$result = @{
    hookSpecificOutput = @{
        hookEventName            = "PreToolUse"
        permissionDecision       = "deny"
        permissionDecisionReason = $reason
    }
} | ConvertTo-Json -Compress

Write-Output $result
exit 0
