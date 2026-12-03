# Dev Harness - scope guard (Windows, PreToolUse)
#
# 두 가지 조사 경계를 hook 단에서 강제한다. 산문 규칙만으로는 규칙을 어기는 쪽과 읽는 쪽이 같아 저항이 없다.
#   A. 문서 모드: .claude/.doc-scope.json 이 있으면 allow 에 없는 조사 채널(structure/web/context7)을 막는다.
#   B. 소스 읽기: .claude/hooks/scope-guard.json 의 sourcePaths(엔진·패키지 소스) 아래를 읽거나 검색하면,
#      사용자 승인 마커 .claude/.source-allow.json 이 없는 한 막는다. 프로젝트 코드는 대상이 아니다.
# 마커는 만든 세션에서만, 6시간 동안만 유효하다. 해제를 잊어도 다음 대화가 막히지 않게 하기 위해서다.
# 이 hook 은 어떤 경우에도 실패로 작업을 멈추지 않는다(입력·설정을 못 읽으면 통과).
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$raw = [Console]::In.ReadToEnd()
if ([string]::IsNullOrWhiteSpace($raw)) { exit 0 }
try { $data = $raw | ConvertFrom-Json } catch { exit 0 }

$hookDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$projectDir = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { Split-Path -Parent (Split-Path -Parent $hookDir) }
$sessionId = [string]$data.session_id
$tool = [string]$data.tool_name
$TTL_HOURS = 6

function Write-Deny([string]$reason) {
    @{
        hookSpecificOutput = @{
            hookEventName            = "PreToolUse"
            permissionDecision       = "deny"
            permissionDecisionReason = $reason
        }
    } | ConvertTo-Json -Compress -Depth 5 | Write-Output
    exit 0
}

# 유효한 마커면 객체, 아니면 $null. 다른 세션 마커는 무시, 만료 마커는 지운다.
function Get-ActiveMarker([string]$path) {
    if (-not (Test-Path -LiteralPath $path)) { return $null }
    try { $m = Get-Content -LiteralPath $path -Raw -Encoding UTF8 | ConvertFrom-Json } catch { return $null }
    if ($null -eq $m) { return $null }
    if ($m.session_id -and $sessionId -and ($m.session_id -ne $sessionId)) { return $null }
    if ($m.created) {
        try {
            $created = [datetime]::Parse([string]$m.created, [Globalization.CultureInfo]::InvariantCulture, [Globalization.DateTimeStyles]::RoundtripKind)
            if ((((Get-Date).ToUniversalTime()) - $created.ToUniversalTime()).TotalHours -gt $TTL_HOURS) {
                try { Remove-Item -LiteralPath $path -Force -ErrorAction Stop } catch { }
                return $null
            }
        } catch { }
    }
    return $m
}

function Get-InputProp([string]$name) {
    if ($null -eq $data.tool_input) { return $null }
    $p = $data.tool_input.PSObject.Properties[$name]
    if ($p) { return $p.Value } else { return $null }
}

$command = [string](Get-InputProp "command")
$searchyCmd = '(?i)(^|[|;&`(\s])(rg|grep|egrep|ag|ack|fd|find|tree|Select-String|sls|Get-ChildItem|gci)\b'
$isSearchyCmd = ($command -match $searchyCmd) -or ($command -match '(?i)\bls\s+-\w*[Rr]') -or ($command -match '(?i)\bdir\s+/s')

# ---------------- A. 문서 모드 ----------------
$docMarker = Get-ActiveMarker (Join-Path $projectDir ".claude\.doc-scope.json")
if ($docMarker) {
    $allowed = @()
    if ($docMarker.allow) { $allowed = @($docMarker.allow) }
    $need = $null
    if ($tool -match '^(Grep|Glob)$') { $need = "structure" }
    elseif ($tool -match '^(WebSearch|WebFetch)$') { $need = "web" }
    elseif ($tool -match 'context7') { $need = "context7" }
    elseif ($tool -match '^(Task|Agent)$') {
        $sub = [string](Get-InputProp "subagent_type")
        if (-not $sub) { $sub = [string](Get-InputProp "agent_type") }
        if (-not $sub) { $sub = [string](Get-InputProp "name") }
        # doc-writer 는 탐색 도구가 없는 문서 전용 Agent 라 항상 허용한다.
        if ($sub -notmatch '^doc[-_]writer$') { $need = "structure" }
    }
    elseif ($tool -match '^(Bash|PowerShell)$' -and $isSearchyCmd) { $need = "structure" }

    if ($need -and -not ($allowed -contains $need)) {
        $labels = @{ structure = "프로젝트 구조 확인·코드 탐색"; web = "인터넷 검색"; context7 = "Context7 문서 조회" }
        Write-Deny @"
[문서 작성 모드] '$($labels[$need])' 은(는) 아직 사용자 승인을 받지 않은 조사 채널입니다.

이 모드에서는 사용자가 직접 참조로 넣은 파일만 근거로 씁니다. 스스로 조사하지 마세요.
1. 지금까지 쓴 초안에서 비어 있는 항목을 모읍니다.
2. 필요한 조사 채널(인터넷 검색 / Context7 / 프로젝트 구조 확인)을 사용자에게 한 번에 묻습니다.
3. 승인받은 채널만 .claude/.doc-scope.json 의 allow 배열에 추가한 뒤 다시 시도합니다 (이번 건은 "$need").

문서 작업이 끝났으면 .claude/.doc-scope.json 을 삭제해 모드를 해제합니다.
"@
    }
}

# ---------------- B. 엔진·패키지 소스 ----------------
if ($tool -notmatch '^(Read|Grep|Glob|Bash|PowerShell)$') { exit 0 }
if ($tool -match '^(Bash|PowerShell)$') {
    $readyCmd = '(?i)(^|[|;&`(\s])(cat|head|tail|less|more|sed|awk|type|gc|Get-Content|strings)\b'
    if (-not ($isSearchyCmd -or ($command -match $readyCmd))) { exit 0 }
}

$cfgPath = Join-Path $projectDir ".claude\hooks\scope-guard.json"
if (-not (Test-Path -LiteralPath $cfgPath)) { exit 0 }
try { $cfg = Get-Content -LiteralPath $cfgPath -Raw -Encoding UTF8 | ConvertFrom-Json } catch { exit 0 }
$sourcePaths = @()
if ($cfg -and $cfg.sourcePaths) { $sourcePaths = @($cfg.sourcePaths | Where-Object { $_ -and "$_".Trim() }) }
if ($sourcePaths.Count -eq 0) { exit 0 }
if (Get-ActiveMarker (Join-Path $projectDir ".claude\.source-allow.json")) { exit 0 }

$baseDir = if ($data.cwd) { [string]$data.cwd } else { $projectDir }

# 비교용 정규화: 절대 경로, 슬래시 통일, 소문자, 끝 슬래시 제거. 와일드카드는 그 앞까지만 쓴다.
function ConvertTo-NormPath([string]$p, [string]$base) {
    if ([string]::IsNullOrWhiteSpace($p)) { return $null }
    $p = $p.Trim().Trim('"').Trim("'")
    $wild = $p.IndexOfAny([char[]]@('*', '?', '[', '{'))
    if ($wild -ge 0) { $p = $p.Substring(0, $wild) }
    if ([string]::IsNullOrWhiteSpace($p)) { $p = "." }
    if ($p.StartsWith("~")) { $p = $env:USERPROFILE + $p.Substring(1) }
    if ($p -match '^/([a-zA-Z])(/.*)?$') { $p = $Matches[1] + ":" + $(if ($Matches[2]) { $Matches[2] } else { "/" }) }
    try {
        if (-not [System.IO.Path]::IsPathRooted($p)) { $p = Join-Path $base $p }
        $p = [System.IO.Path]::GetFullPath($p)
    } catch { }
    return (($p -replace '\\', '/').TrimEnd('/')).ToLowerInvariant()
}

$normSources = @()
foreach ($sp in $sourcePaths) {
    $n = ConvertTo-NormPath ([string]$sp) $projectDir
    if ($n) { $normSources += [pscustomobject]@{ Raw = [string]$sp; Norm = $n; Rel = ((([string]$sp) -replace '\\', '/').Trim('/')).ToLowerInvariant() } }
}

# Glob 의 {a,b} 를 펼친다. '{uv.lock,.venv/...}'처럼 중괄호로 시작하는 패턴이 검사를 비껴가지 않게.
function Expand-Braces([string]$p, [int]$depth = 0) {
    $m = [regex]::Match($p, '\{([^{}]*)\}')
    if (-not $m.Success -or $depth -gt 4) { return ,@($p) }
    $out = @()
    foreach ($alt in $m.Groups[1].Value.Split(',')) {
        $out += Expand-Braces ($p.Substring(0, $m.Index) + $alt + $p.Substring($m.Index + $m.Length)) ($depth + 1)
    }
    return ,@($out | Select-Object -First 64)
}

$hit = $null
$target = $null
if ($tool -match '^(Read|Grep|Glob)$') {
    $cands = @()
    if ($tool -eq "Read") { $cands += [string](Get-InputProp "file_path") }
    else {
        $pathArg = [string](Get-InputProp "path")
        if ($pathArg) { $cands += $pathArg }
        if ($tool -eq "Glob") {
            $pat = [string](Get-InputProp "pattern")
            if ($pat) {
                foreach ($alt in (Expand-Braces $pat)) { $cands += $(if ($pathArg) { (Join-Path $pathArg $alt) } else { $alt }) }
            }
        }
    }
    foreach ($c in $cands) {
        $n = ConvertTo-NormPath $c $baseDir
        if (-not $n) { continue }
        foreach ($s in $normSources) {
            if ($n -eq $s.Norm -or $n.StartsWith($s.Norm + "/")) { $hit = $s; $target = $c; break }
        }
        if ($hit) { break }
    }
} else {
    $cmdNorm = ($command -replace '\\', '/').ToLowerInvariant()
    foreach ($s in $normSources) {
        if ($cmdNorm.Contains($s.Norm) -or ($s.Rel -and $cmdNorm.Contains($s.Rel))) { $hit = $s; $target = $command; break }
    }
}
if (-not $hit) { exit 0 }

Write-Deny @"
[조사 범위] '$target' 은(는) 엔진·패키지 소스입니다 (scope-guard.json sourcePaths: $($hit.Raw)).
엔진·패키지 소스는 읽기 전에 사용자에게 묻습니다. 프로젝트 코드는 이 제한과 무관합니다.
1. 공식 문서(.claude/harness-stack.md §12 의 URL, Context7, 웹)로 먼저 확인했는지 봅니다. 대부분 여기서 끝납니다.
2. 그래도 소스가 필요하면, 문서로 무엇이 부족한지 한 줄과 함께 사용자에게 소스 조사 허락을 묻습니다.
3. 승인되면 .claude/.source-allow.json 에 {"session_id":"<이번 세션 id>","created":"<UTC ISO8601>"} 를 쓰고 다시 시도합니다.
   이 승인은 이번 세션에서 $TTL_HOURS 시간 동안만 유효합니다. 승인 없이 마커를 만들지 않습니다.
"@
