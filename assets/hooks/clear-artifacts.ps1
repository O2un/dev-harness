# artifacts 폴더 수동 초기화 (chain-log, improvement-log 제외)

$ErrorActionPreference = 'Stop'

$HookDir     = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectDir  = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } `
               else { Split-Path -Parent (Split-Path -Parent $HookDir) }
$ArtifactDir = if ($env:ARTIFACT_DIR) { $env:ARTIFACT_DIR } `
               else { Join-Path $ProjectDir 'artifacts' }

$exclude = @('chain-log.md', 'improvement-log.md')

if (Test-Path $ArtifactDir) {
    $removed = Get-ChildItem -Path $ArtifactDir -Filter '*.md' -ErrorAction SilentlyContinue |
        Where-Object { $exclude -notcontains $_.Name }
    $removed | Remove-Item -Force -ErrorAction SilentlyContinue
    $count = ($removed | Measure-Object).Count
    if ($count -gt 0) {
        [Console]::Error.WriteLine("artifacts cleared ($count files)")
    }
}

exit 0
