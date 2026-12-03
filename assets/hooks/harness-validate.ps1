# Dev Harness - Gate 1~3 자동 검증 Stop hook (Windows)
#
# .claude/hooks/gates.json 설정을 읽어 4단계 검증 게이트의 1~3단계를 자동으로 수행한다.
# 게이트 type:
#   command : 셸 명령 실행 → exit code / failRegex / passRegex 로 판정 (빌드, 테스트, 프로세스 샘플링)
#   mcp     : MCP 서버(Streamable HTTP /mcp)에 JSON-RPC 로 tools/call · resources/read 를 순서대로 실행
#   manual  : 자동화 수단이 없음 → "🔧 수동 검증 필요" 로 기록하고 차단하지 않음
# 결과는 (a) Claude Stop 차단 {"decision":"block"} (b) artifacts/02-validation.md 두 곳에 남는다.
# gates.json 이 없거나 MCP 서버가 안 떠 있으면 차단하지 않고 "수동 검증 필요" 로 기록한 뒤 종료한다.
#
# 재시도 정책: 검증 실패 시 최대 VALIDATE_MAX_RETRIES(기본 2)회까지 {"decision":"block"} 로 Claude Stop 을
# 막고 수정을 유도한다. 그 이상 계속 실패하면 더 이상 막지 않는다(무한 루프 방지). Stop hook 입력의
# stop_hook_active 로 재시도 사이클을 식별해 그때는 요청 마커 없이도 항상 재검증한다.
#
# 환경변수: CLAUDE_PROJECT_DIR, ARTIFACT_DIR, GATES_FILE, MCP_URL, VALIDATE_MAX_RETRIES
# 주의: 이 파일은 UTF-8 BOM 으로 저장해야 한다 (Windows PowerShell 5.1 의 한글/이모지 처리).
# stdout 에는 decision JSON 외에 아무것도 쓰지 않는다. 로그는 모두 stderr.

$ErrorActionPreference = "Stop"
try { [Console]::OutputEncoding = New-Object System.Text.UTF8Encoding($false) } catch { }

# ---- 상태 문자열 (viewer.html 이 이모지로 파싱하므로 바꾸지 않는다) ----
$ST_PASS   = "✅ 통과"
$ST_FAIL   = "❌ 실패"
$ST_WAIT   = "⏳ 대기"
$ST_MANUAL = "🔧 수동 검증 필요"
$ST_SKIP   = "➖ 스킵"
$DefaultGateNames = @("빌드/컴파일", "런타임 시작·로그", "자동 테스트")

# ---- 프로젝트/artifacts 경로 해석 ----
$HookDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ProjectDir = if ($env:CLAUDE_PROJECT_DIR) { $env:CLAUDE_PROJECT_DIR } else { Split-Path -Parent (Split-Path -Parent $HookDir) }
$ArtifactDir = if ($env:ARTIFACT_DIR) { $env:ARTIFACT_DIR } else { Join-Path $ProjectDir "artifacts" }
$ValidationFile = Join-Path $ArtifactDir "02-validation.md"
$StateDir = Join-Path $HookDir ".viewer-state"
$GatesFile = if ($env:GATES_FILE) { $env:GATES_FILE } else { Join-Path $HookDir "gates.json" }

function Log { param([string]$Message) [Console]::Error.WriteLine("harness-validate: $Message") }

# ---- Stop hook 표준 입력(JSON, stdin) 파싱: stop_hook_active 확인 ----
$script:StopHookActive = $false
try {
    if ([Console]::IsInputRedirected) {
        $rawStdin = [Console]::In.ReadToEnd()
        if (-not [string]::IsNullOrWhiteSpace($rawStdin)) {
            $stdinJson = $rawStdin | ConvertFrom-Json
            if ($stdinJson.PSObject.Properties.Name -contains "stop_hook_active") {
                $script:StopHookActive = [bool]$stdinJson.stop_hook_active
            }
        }
    }
} catch { }

# ---- 재시도 카운터 ----
$FailCountFile = Join-Path $StateDir "validate-fail-count.txt"
$MaxRetries = if ($env:VALIDATE_MAX_RETRIES) { [int]$env:VALIDATE_MAX_RETRIES } else { 2 }

function Get-FailCount {
    if (Test-Path $FailCountFile) {
        try {
            $v = 0
            $text = (Get-Content $FailCountFile -ErrorAction Stop | Select-Object -First 1).Trim()
            if ([int]::TryParse($text, [ref]$v)) { return $v }
        } catch { }
    }
    return 0
}

function Set-FailCount {
    param([int]$Count)
    try {
        New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
        "$Count" | Out-File -FilePath $FailCountFile -Encoding ascii -Force
    } catch { }
}

# ---- 트리거 게이트: artifacts/.viewer-state/validate-requested 마커가 있을 때만 검증한다.
#      tool-operator(없으면 Orchestrator)가 검증 준비를 마쳤을 때, 또는 사람이 직접 만든다.
#      stop_hook_active=true(우리 hook 의 block 으로 생긴 재시도)면 마커 없이도 항상 재검증한다. ----
$RequestFile = Join-Path $ArtifactDir ".viewer-state\validate-requested"
$LastRunFile = Join-Path $StateDir "last-validated-ts.txt"

if ($script:StopHookActive) {
    Log "stop_hook_active=true (retry continuation). Skipping trigger-file gate."
} elseif (-not (Test-Path $RequestFile)) {
    Log "no validate-requested marker at $RequestFile. Skipping. Create it (or ask tool-operator to) to run validation."
    exit 0
} else {
    try { Remove-Item -Path $RequestFile -Force -ErrorAction SilentlyContinue } catch { }
    Set-FailCount 0
}

function Stamp-LastRun {
    try {
        New-Item -ItemType Directory -Force -Path $StateDir | Out-Null
        (Get-Date -Format "o") | Out-File -FilePath $LastRunFile -Encoding ascii -Force
        New-Item -ItemType File -Force -Path (Join-Path $StateDir "validation-done") | Out-Null
    } catch { }
}

function Now-Ts { (Get-Date).ToString("yyyy-MM-dd HH:mm") }
function Now-Hm { (Get-Date).ToString("HH:mm") }

function Get-Prop {
    param($Obj, [string]$Name, $Default = $null)
    if ($null -eq $Obj) { return $Default }
    $p = $Obj.PSObject.Properties[$Name]
    if ($null -ne $p -and $null -ne $p.Value) { return $p.Value }
    return $Default
}

# ---- 02-validation.md 기록 ----
# $Rows: 3개 해시테이블 @{ Name; Status } (1~3단계). 4단계는 항상 고정 행.
function Write-Validation {
    param([array]$Rows, [string]$Author, [string]$Detail)
    Stamp-LastRun
    try {
        if (-not (Test-Path $ArtifactDir)) { New-Item -ItemType Directory -Force $ArtifactDir | Out-Null }
    } catch { return }

    $hm = Now-Hm
    $sb = New-Object System.Text.StringBuilder
    [void]$sb.AppendLine("# 02. 검증 (4단계 게이트)")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("작성: $Author")
    [void]$sb.AppendLine("일시: $(Now-Ts)")
    [void]$sb.AppendLine("")
    [void]$sb.AppendLine("## 게이트 진행 요약")
    [void]$sb.AppendLine("| 단계 | 결과 | 시간 |")
    [void]$sb.AppendLine("| --- | --- | --- |")
    for ($i = 0; $i -lt 3; $i++) {
        $row = $Rows[$i]
        [void]$sb.AppendLine("| $($i + 1). $($row.Name) | $($row.Status) | $hm |")
    }
    [void]$sb.AppendLine("| 4. 사용자 확인 | ⏳ 대기 (hooks 뷰어에서 제출 예정) | - |")
    [void]$sb.AppendLine("")
    if ($Detail) { [void]$sb.AppendLine($Detail) }

    try {
        $utf8 = New-Object System.Text.UTF8Encoding($false)
        [System.IO.File]::WriteAllText($ValidationFile, $sb.ToString(), $utf8)
    } catch { }
}

function New-Rows {
    $rows = @()
    for ($i = 0; $i -lt 3; $i++) { $rows += @{ Name = $DefaultGateNames[$i]; Status = $ST_WAIT } }
    return $rows
}

# ---- 게이트 실패: 기록 + 재시도 카운트 증가 + (한도 이내면) Stop 차단 ----
function Fail-Gate {
    param([array]$Rows, [string]$Author, [string]$Prefix, [string]$DetailText, [string]$ExtraDetail)

    $body = "### 실패 상세`n$Prefix`n$DetailText"
    if ($ExtraDetail) { $body = "$ExtraDetail`n`n$body" }
    Write-Validation -Rows $Rows -Author $Author -Detail $body

    $count = (Get-FailCount) + 1
    Set-FailCount $count

    if ($count -le $MaxRetries) {
        Log "Validation failed ($count/$MaxRetries): $Prefix. Blocking Stop so Claude can retry."
        $reason = "검증 실패 ($count/$MaxRetries 회): $Prefix`n$DetailText"
        $decisionJson = (@{ decision = "block"; reason = $reason } | ConvertTo-Json -Compress)
        Write-Output $decisionJson
        exit 0
    } else {
        Log "Validation failed $count times in a row. Giving up retries, letting Stop proceed. Set VALIDATE_MAX_RETRIES to change the threshold."
        Set-FailCount 0
        exit 0
    }
}

# ---- 출력 텍스트 판정 유틸 ----
function Filter-Lines {
    param([string]$Text, [string]$IgnoreRegex)
    if ([string]::IsNullOrEmpty($Text)) { return @() }
    $lines = @($Text -split "`r?`n")
    if ($IgnoreRegex) { $lines = @($lines | Where-Object { $_ -notmatch $IgnoreRegex }) }
    return $lines
}

function Pick-Detail {
    param([string[]]$Lines, [string]$DetailRegex, [int]$MaxLines)
    if ($null -eq $Lines -or $Lines.Count -eq 0) { return "" }
    $picked = @()
    if ($DetailRegex) {
        try {
            $joined = ($Lines -join "`n")
            $ms = [regex]::Matches($joined, $DetailRegex)
            foreach ($m in $ms) { if ($m.Value.Trim()) { $picked += $m.Value.Trim() } }
        } catch { }
    }
    if ($picked.Count -eq 0) {
        $nonEmpty = @($Lines | Where-Object { $_.Trim() })
        $start = [Math]::Max(0, $nonEmpty.Count - $MaxLines)
        if ($nonEmpty.Count -gt 0) { $picked = $nonEmpty[$start..($nonEmpty.Count - 1)] }
    }
    if ($picked.Count -gt $MaxLines) { $picked = $picked[0..($MaxLines - 1)] }
    return ($picked -join "`n")
}

# 결과: @{ Failed=bool; Reason=string }  (Reason 은 실패 사유 한 줄)
function Judge-Text {
    param([string[]]$Lines, $Gate, [bool]$CheckExit, [int]$ExitCode)
    $joined = ($Lines -join "`n")
    $failRegex = Get-Prop $Gate "failRegex"
    $passRegex = Get-Prop $Gate "passRegex"
    if ($failRegex -and $joined -match $failRegex) { return @{ Failed = $true; Reason = "failRegex 매치: $failRegex" } }
    if ($passRegex -and -not ($joined -match $passRegex)) { return @{ Failed = $true; Reason = "passRegex 미매치: $passRegex" } }
    if ($CheckExit) {
        $codes = Get-Prop $Gate "exitCodes" @(0)
        if (-not (@($codes) -contains $ExitCode)) { return @{ Failed = $true; Reason = "exit code $ExitCode (허용: $(@($codes) -join ','))" } }
    }
    return @{ Failed = $false; Reason = "" }
}

function Kill-ProcessTree {
    param([int]$ProcessId)
    try { & cmd.exe /d /c "taskkill /T /F /PID $ProcessId >nul 2>&1" | Out-Null } catch { }
}

function Escape-Arg {
    param([string]$Arg)
    if ($Arg -notmatch '[\s"]') { return $Arg }
    return '"' + ($Arg -replace '(\\*)"', '$1$1\"' -replace '(\\+)$', '$1$1') + '"'
}

# ---- command 게이트 ----
function Invoke-CommandGate {
    param($Gate, $Config)
    $maxLines = [int](Get-Prop $Config "maxDetailLines" 25)
    $cmd = Get-Prop $Gate "commandWindows"
    if ($null -eq $cmd) { $cmd = Get-Prop $Gate "command" }
    if ($null -eq $cmd -or ("$cmd").Trim() -eq "") {
        return @{ Status = "⚠️ 명령 없음"; Detail = "command 필드가 비어 있습니다."; Failed = $false }
    }
    $shell = Get-Prop $Gate "shell" (Get-Prop $Config "shell" "auto")
    $cwdRel = Get-Prop $Gate "cwd" (Get-Prop $Config "cwd" ".")
    $cwd = if ([System.IO.Path]::IsPathRooted($cwdRel)) { $cwdRel } else { Join-Path $ProjectDir $cwdRel }
    $timeoutSec = [int](Get-Prop $Gate "timeoutSec" (Get-Prop $Config "timeoutSec" 300))
    $runForSec = Get-Prop $Gate "runForSec"
    $failOnEarlyExit = [bool](Get-Prop $Gate "failOnEarlyExit" $true)

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    if ($cmd -is [System.Array]) {
        $psi.FileName = "$($cmd[0])"
        $rest = @()
        for ($i = 1; $i -lt $cmd.Count; $i++) { $rest += (Escape-Arg "$($cmd[$i])") }
        $psi.Arguments = ($rest -join " ")
        $display = ($cmd -join " ")
    } else {
        $display = "$cmd"
        switch ($shell) {
            "powershell" { $psi.FileName = "powershell.exe"; $psi.Arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -Command " + (Escape-Arg "$cmd") }
            "sh"         { $psi.FileName = "sh";   $psi.Arguments = "-c " + (Escape-Arg "$cmd") }
            "bash"       { $psi.FileName = "bash"; $psi.Arguments = "-c " + (Escape-Arg "$cmd") }
            default      {
                # cmd.exe 출력은 OEM 코드페이지이므로 chcp 65001 로 UTF-8 출력을 강제한다.
                $psi.FileName = "cmd.exe"; $psi.Arguments = "/d /s /c `"chcp 65001>nul & $cmd`""
                # 첫 토큰이 cmd 내장 명령도, PATH 상의 실행 파일도 아니면 "명령 없음" → 수동 검증 필요
                $first = ("$cmd".Trim() -split '\s+')[0]
                $builtins = @("echo","dir","set","exit","cd","type","copy","del","mkdir","rmdir","call","start","if","for","rem","cls","move","ren","pushd","popd","exit","ver","(")
                if ($first -and ($builtins -notcontains $first.ToLower().TrimStart('(')) -and -not (Get-Command $first -ErrorAction SilentlyContinue)) {
                    $resolved = $null
                    try { $resolved = Get-Command "$first.cmd","$first.exe","$first.bat" -ErrorAction SilentlyContinue | Select-Object -First 1 } catch { }
                    if (-not $resolved -and -not (Test-Path (Join-Path $cwd $first))) {
                        return @{ Status = $ST_MANUAL; Detail = "명령을 찾을 수 없음: $first (PATH 에 없음) — $cmd"; Failed = $false }
                    }
                }
            }
        }
    }
    $psi.WorkingDirectory = $cwd
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true
    $psi.StandardOutputEncoding = [System.Text.Encoding]::UTF8
    $psi.StandardErrorEncoding = [System.Text.Encoding]::UTF8
    $envObj = Get-Prop $Gate "env"
    if ($envObj) { foreach ($p in $envObj.PSObject.Properties) { $psi.EnvironmentVariables[$p.Name] = "$($p.Value)" } }

    Log "Gate $($Gate.id) command: $display (cwd=$cwd)"
    $proc = New-Object System.Diagnostics.Process
    $proc.StartInfo = $psi
    try {
        [void]$proc.Start()
    } catch {
        return @{ Status = $ST_MANUAL; Detail = "명령을 찾을 수 없음: $display ($($_.Exception.Message))"; Failed = $false }
    }
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()

    $timedOut = $false
    $sampled = $false
    $exitedEarly = $false
    if ($null -ne $runForSec) {
        $exited = $proc.WaitForExit([int]([double]$runForSec * 1000))
        if ($exited) { $exitedEarly = $true } else { $sampled = $true; Kill-ProcessTree $proc.Id; [void]$proc.WaitForExit(5000) }
    } else {
        $exited = $proc.WaitForExit($timeoutSec * 1000)
        if (-not $exited) { $timedOut = $true; Kill-ProcessTree $proc.Id; [void]$proc.WaitForExit(5000) }
    }
    $done = [System.Threading.Tasks.Task]::WaitAll(@($outTask, $errTask), 10000)
    $stdout = if ($outTask.IsCompleted) { $outTask.Result } else { "" }
    $stderr = if ($errTask.IsCompleted) { $errTask.Result } else { "" }
    $exitCode = 0
    try { $exitCode = $proc.ExitCode } catch { }
    $logFile = Get-Prop $Gate "logFile"
    $text = "$stdout`n$stderr"
    if ($logFile) {
        $lf = if ([System.IO.Path]::IsPathRooted($logFile)) { $logFile } else { Join-Path $ProjectDir $logFile }
        try { if (Test-Path $lf) { $text = Get-Content $lf -Raw -Encoding UTF8 } } catch { }
    }
    $lines = Filter-Lines $text (Get-Prop $Gate "ignoreRegex")
    $detail = Pick-Detail $lines (Get-Prop $Gate "detailRegex") $maxLines

    if (-not $sampled -and -not $timedOut -and ($exitCode -eq 9009 -or $text -match "is not recognized as an internal or external command|command not found")) {
        return @{ Status = $ST_MANUAL; Detail = "명령을 찾을 수 없음: $display`n$detail"; Failed = $false }
    }
    if ($timedOut) {
        return @{ Status = "$ST_FAIL (timeout ${timeoutSec}s)"; Detail = "제한 시간 ${timeoutSec}s 초과: $display`n$detail"; Failed = $true }
    }
    if ($sampled) {
        $j = Judge-Text $lines $Gate $false 0
        if ($j.Failed) { return @{ Status = $ST_FAIL; Detail = "$($j.Reason)`n$detail"; Failed = $true } }
        return @{ Status = $ST_PASS; Detail = "${runForSec}s 실행 샘플링 통과: $display"; Failed = $false }
    }
    if ($exitedEarly -and $failOnEarlyExit -and $exitCode -ne 0) {
        return @{ Status = $ST_FAIL; Detail = "runForSec 이전에 비정상 종료 (exit $exitCode): $display`n$detail"; Failed = $true }
    }
    $j = Judge-Text $lines $Gate (-not $exitedEarly) $exitCode
    if ($j.Failed) { return @{ Status = $ST_FAIL; Detail = "$($j.Reason): $display`n$detail"; Failed = $true } }
    return @{ Status = $ST_PASS; Detail = "exit $exitCode : $display"; Failed = $false }
}

# ---- MCP (JSON-RPC over Streamable HTTP) ----
$script:McpSessions = @{}
$script:RequestId = 0

function Send-McpRequest {
    param([string]$Url, [hashtable]$Payload, [int]$TimeoutSec)
    $headers = @{
        "Content-Type" = "application/json"
        "Accept"       = "application/json, text/event-stream"
    }
    if ($script:McpSessions.ContainsKey($Url)) { $headers["Mcp-Session-Id"] = $script:McpSessions[$Url] }

    $body = $Payload | ConvertTo-Json -Depth 20 -Compress
    $response = Invoke-WebRequest -Uri $Url -Method Post -Headers $headers -Body ([System.Text.Encoding]::UTF8.GetBytes($body)) -UseBasicParsing -TimeoutSec $TimeoutSec

    $sessionHeader = $response.Headers["Mcp-Session-Id"]
    if ($sessionHeader) {
        if ($sessionHeader -is [array]) { $script:McpSessions[$Url] = $sessionHeader[0] } else { $script:McpSessions[$Url] = $sessionHeader }
    }
    if ([string]::IsNullOrWhiteSpace($response.Content)) { return $null }
    $content = $response.Content.Trim()
    if ($content -match "(?m)^data:\s*(.+)$") { $content = $Matches[1].Trim() }
    if ([string]::IsNullOrWhiteSpace($content)) { return $null }
    return $content | ConvertFrom-Json
}

function Initialize-McpSession {
    param([string]$Url, [string]$ProtocolVersion, [string]$ClientName, [int]$TimeoutSec)
    $script:RequestId += 1
    Send-McpRequest $Url @{
        jsonrpc = "2.0"; id = $script:RequestId; method = "initialize"
        params  = @{ protocolVersion = $ProtocolVersion; capabilities = @{}; clientInfo = @{ name = $ClientName; version = "2.0" } }
    } $TimeoutSec | Out-Null
    Send-McpRequest $Url @{ jsonrpc = "2.0"; method = "notifications/initialized"; params = @{} } $TimeoutSec | Out-Null
}

function Convert-ToHashtable {
    param($Obj)
    if ($null -eq $Obj) { return @{} }
    if ($Obj -is [hashtable]) { return $Obj }
    $h = @{}
    foreach ($p in $Obj.PSObject.Properties) { $h[$p.Name] = $p.Value }
    return $h
}

function Invoke-McpTool {
    param([string]$Url, [string]$ToolName, $Arguments, [int]$TimeoutSec)
    $script:RequestId += 1
    return Send-McpRequest $Url @{ jsonrpc = "2.0"; id = $script:RequestId; method = "tools/call"; params = @{ name = $ToolName; arguments = (Convert-ToHashtable $Arguments) } } $TimeoutSec
}

function Read-McpResource {
    param([string]$Url, [string]$Uri, [int]$TimeoutSec)
    $script:RequestId += 1
    return Send-McpRequest $Url @{ jsonrpc = "2.0"; id = $script:RequestId; method = "resources/read"; params = @{ uri = $Uri } } $TimeoutSec
}

# 결과 텍스트 추출: structuredContent → content[].text(JSON 이면 data/message) → resources contents[].text
function Get-McpText {
    param($Result)
    if ($null -eq $Result) { return "" }
    $r = $Result.result
    if ($null -eq $r) { return "" }
    $payload = $null
    if ($r.PSObject.Properties["structuredContent"] -and $r.structuredContent) { $payload = $r.structuredContent }
    elseif ($r.PSObject.Properties["content"]) {
        $text = ($r.content | Where-Object { $_.type -eq "text" } | Select-Object -First 1).text
        if ([string]::IsNullOrWhiteSpace($text)) { return "" }
        try { $payload = $text | ConvertFrom-Json } catch { return "$text" }
    }
    elseif ($r.PSObject.Properties["contents"]) {
        $text = ($r.contents | Select-Object -First 1).text
        return "$text"
    }
    if ($null -eq $payload) { return "" }
    if ($payload -is [string]) { return $payload }
    $data = Get-Prop $payload "data"
    if ($null -ne $data) {
        if ($data -is [System.Array]) { return (($data | ForEach-Object { "$_" }) -join "`n") }
        if ($data -is [string]) { return $data }
        return ($data | ConvertTo-Json -Depth 10 -Compress)
    }
    $msg = Get-Prop $payload "message"
    if ($msg) { return "$msg" }
    return ($payload | ConvertTo-Json -Depth 10 -Compress)
}

# poll untilRegex 대상. 응답 안의 텍스트(JSON 이면 원문 그대로)를 먼저 보고,
# 이전 동작과의 호환을 위해 result 전체를 직렬화한 문자열도 함께 본다.
# result 전체 직렬화만 쓰면 text 안 JSON 의 따옴표가 \" 로 이스케이프돼
# '"key":\s*false' 같은 패턴이 절대 맞지 않는다.
function Get-PollTexts {
    param($Result)
    $texts = New-Object System.Collections.Generic.List[string]
    if ($null -eq $Result -or $null -eq $Result.result) { return ,$texts }
    $r = $Result.result
    $sc = Get-Prop $r "structuredContent"
    if ($null -ne $sc) { $texts.Add(($sc | ConvertTo-Json -Depth 20 -Compress)) }
    if ($r.PSObject.Properties["content"]) {
        foreach ($item in @($r.content)) { if ($item -and $item.type -eq "text" -and $item.text) { $texts.Add("$($item.text)") } }
    }
    if ($r.PSObject.Properties["contents"]) {
        foreach ($item in @($r.contents)) { if ($item -and $item.text) { $texts.Add("$($item.text)") } }
    }
    $texts.Add(($r | ConvertTo-Json -Depth 20 -Compress))
    return ,$texts
}

function Test-McpError {
    param($Result)
    if ($null -eq $Result) { return $null }
    if ($Result.PSObject.Properties["error"] -and $Result.error) { return "$($Result.error.message)" }
    $r = $Result.result
    if ($null -ne $r) {
        if ((Get-Prop $r "isError") -eq $true) { return (Get-McpText $Result) }
        $sc = Get-Prop $r "structuredContent"
        if ($sc -and (Get-Prop $sc "success") -eq $false) { return (Get-McpText $Result) }
        if ($r.PSObject.Properties["content"]) {
            $text = ($r.content | Where-Object { $_.type -eq "text" } | Select-Object -First 1).text
            if ($text) { try { $p = $text | ConvertFrom-Json; if ((Get-Prop $p "success") -eq $false) { return (Get-McpText $Result) } } catch { } }
        }
    }
    return $null
}

function Invoke-McpGate {
    param($Gate, $Config)
    $maxLines = [int](Get-Prop $Config "maxDetailLines" 25)
    $mcpCfg = Get-Prop $Config "mcp"
    $url = if ($env:MCP_URL) { $env:MCP_URL } else { Get-Prop $Gate "url" (Get-Prop $mcpCfg "url" "http://127.0.0.1:8000/mcp") }
    $protocol = Get-Prop $Gate "protocolVersion" (Get-Prop $mcpCfg "protocolVersion" "2024-11-05")
    $client = Get-Prop $Gate "clientName" (Get-Prop $mcpCfg "clientName" "harness-validate-hook")
    $timeout = [int](Get-Prop $Gate "timeoutSec" (Get-Prop $mcpCfg "timeoutSec" 15))

    if (-not $script:McpSessions.ContainsKey($url)) {
        try { Initialize-McpSession $url $protocol $client $timeout }
        catch { return @{ Status = $ST_MANUAL; Detail = "MCP 연결 실패 ${url}: $($_.Exception.Message)"; Failed = $false } }
        if (-not $script:McpSessions.ContainsKey($url)) { $script:McpSessions[$url] = "" }
    }

    $steps = Get-Prop $Gate "steps"
    if ($null -eq $steps) {
        if (Get-Prop $Gate "tool") { $steps = @($Gate) } else { return @{ Status = "⚠️ steps 없음"; Detail = "mcp 게이트에 steps 또는 tool 이 없습니다."; Failed = $false } }
    }
    $failed = $false; $failReason = ""; $captured = @()
    foreach ($step in @($steps)) {
        $always = [bool](Get-Prop $step "always" $false)
        if ($failed -and -not $always) { continue }
        $ignoreError = [bool](Get-Prop $step "ignoreError" $false)
        try {
            $sleepSec = Get-Prop $step "sleepSec"
            $poll = Get-Prop $step "poll"
            $tool = Get-Prop $step "tool"
            $resource = Get-Prop $step "resource"
            $text = ""
            if ($null -ne $sleepSec) {
                Start-Sleep -Milliseconds ([int]([double]$sleepSec * 1000))
                continue
            }
            elseif ($null -ne $poll) {
                $pTimeout = [double](Get-Prop $poll "timeoutSec" 60)
                $pInterval = [double](Get-Prop $poll "intervalSec" 0.5)
                $until = Get-Prop $poll "untilRegex"
                $deadline = (Get-Date).AddSeconds($pTimeout)
                $ok = $false
                do {
                    $res = if (Get-Prop $poll "tool") { Invoke-McpTool $url (Get-Prop $poll "tool") (Get-Prop $poll "args" @{}) $timeout } else { Read-McpResource $url (Get-Prop $poll "resource") $timeout }
                    $hit = $false
                    if (-not $until) { $hit = $true }
                    else { foreach ($t in (Get-PollTexts $res)) { if ($t -match $until) { $hit = $true; break } } }
                    if ($hit) { $ok = $true; break }
                    Start-Sleep -Milliseconds ([int]($pInterval * 1000))
                } while ((Get-Date) -lt $deadline)
                if (-not $ok) { throw "poll timeout ${pTimeout}s (untilRegex: $until)" }
                continue
            }
            elseif ($tool) {
                $res = Invoke-McpTool $url $tool (Get-Prop $step "args" @{}) $timeout
                $err = Test-McpError $res
                if ($null -ne $err -and -not $ignoreError) { throw "tool '$tool' error: $err" }
                $text = Get-McpText $res
            }
            elseif ($resource) {
                $res = Read-McpResource $url $resource $timeout
                $err = Test-McpError $res
                if ($null -ne $err -and -not $ignoreError) { throw "resource '$resource' error: $err" }
                $text = Get-McpText $res
            }
            else { continue }

            $lines = Filter-Lines $text (Get-Prop $step "ignoreRegex")
            if ([bool](Get-Prop $step "capture" $false)) { $captured += (Pick-Detail $lines (Get-Prop $step "detailRegex") $maxLines) }
            $j = Judge-Text $lines $step $false 0
            if ($j.Failed -and -not $always) {
                $failed = $true
                $failReason = "step '$(if ($tool) { $tool } else { $resource })': $($j.Reason)"
                $captured += (Pick-Detail $lines (Get-Prop $step "detailRegex") $maxLines)
            }
        } catch {
            if ($ignoreError) { continue }
            if ($always) { Log "always-step failed (ignored): $($_.Exception.Message)"; continue }
            $failed = $true
            $failReason = "$($_.Exception.Message)"
        }
    }
    $detail = (($captured | Where-Object { $_ }) -join "`n")
    if ($failed) { return @{ Status = $ST_FAIL; Detail = "$failReason`n$detail"; Failed = $true } }
    return @{ Status = $ST_PASS; Detail = "MCP $url 통과`n$detail"; Failed = $false }
}

function Invoke-ManualGate {
    param($Gate)
    $items = @(Get-Prop $Gate "checklist" @())
    $md = ""
    $n = 1
    foreach ($it in $items) { $md += "$n. [ ] $it`n"; $n++ }
    return @{ Status = $ST_MANUAL; Detail = $md.TrimEnd(); Failed = $false }
}

# ================= 메인 =================
$cfg = $null
$cfgError = ""
if (Test-Path $GatesFile) {
    try { $cfg = Get-Content $GatesFile -Raw -Encoding UTF8 | ConvertFrom-Json } catch { $cfgError = "$($_.Exception.Message)" }
} else { $cfgError = "파일 없음: $GatesFile" }

if ($null -eq $cfg) {
    $rows = New-Rows
    foreach ($r in $rows) { $r.Status = $ST_MANUAL }
    Write-Validation -Rows $rows -Author "harness-validate hook (gates.json 없음/오류 → 수동 검증 필요)" -Detail "## 수동 검증 체크리스트 (gates.json 미설정)
1. [ ] 빌드/컴파일 명령을 직접 실행해 에러가 없는지 확인
2. [ ] 애플리케이션(또는 에디터)을 실행해 시작 직후 에러 로그·예외가 없는지 확인
3. [ ] 자동 테스트를 직접 실행해 통과하는지 확인
4. [ ] 이상 시 로그를 복사해 debugger 에 전달

> gates.json 을 읽지 못해 1~3단계 자동 검증을 건너뛰었습니다 ($cfgError). 직접 확인 후 4단계에 입력하세요."
    exit 0
}

$stackName = Get-Prop $cfg "stack" "unknown"
$author = "harness-validate hook (gates.json: $stackName)"
$rows = New-Rows
$summary = @()
$manualBlocks = @()

for ($id = 1; $id -le 3; $id++) {
    $i = $id - 1
    $gate = @(Get-Prop $cfg "gates" @()) | Where-Object { (Get-Prop $_ "id") -eq $id } | Select-Object -First 1
    if ($null -eq $gate) {
        $rows[$i].Status = $ST_SKIP
        $summary += "- ${id}단계 $($rows[$i].Name): gates.json 에 정의 없음"
        continue
    }
    $name = Get-Prop $gate "name" $DefaultGateNames[$i]
    $rows[$i].Name = $name
    if ((Get-Prop $gate "enabled" $true) -eq $false) {
        $rows[$i].Status = $ST_SKIP
        $summary += "- ${id}단계 ${name}: enabled=false"
        continue
    }
    $missing = @()
    foreach ($req in @(Get-Prop $gate "requires" @())) {
        $full = if ([System.IO.Path]::IsPathRooted($req)) { $req } else { Join-Path $ProjectDir $req }
        if (-not (Test-Path $full)) { $missing += $req }
    }
    if ($missing.Count -gt 0) {
        $rows[$i].Status = "⚠️ 미실행 (누락: $($missing -join ', '))"
        $summary += "- ${id}단계 ${name}: 전제 파일 누락 → $($missing -join ', ')"
        continue
    }

    $type = "$(Get-Prop $gate 'type' 'manual')".ToLower()
    $res = $null
    try {
        switch ($type) {
            "command" { $res = Invoke-CommandGate $gate $cfg }
            "mcp"     { $res = Invoke-McpGate $gate $cfg }
            "manual"  { $res = Invoke-ManualGate $gate }
            default   { $res = @{ Status = "⚠️ 알 수 없는 type ($type)"; Detail = ""; Failed = $false } }
        }
    } catch {
        $res = @{ Status = $ST_FAIL; Detail = "게이트 실행 중 예외: $($_.Exception.Message)"; Failed = $true }
    }
    $rows[$i].Status = $res.Status
    if ($type -eq "manual") { $manualBlocks += "### ${id}단계 ${name} 수동 체크리스트`n$($res.Detail)" }

    if ($res.Failed) {
        $onFail = "$(Get-Prop $gate 'onFail' 'block')".ToLower()
        if ($onFail -eq "warn") {
            $rows[$i].Status = "⚠️ 경고"
            $summary += "- ${id}단계 ${name}: 실패했지만 onFail=warn → 계속`n  $($res.Detail -replace "`n", "`n  ")"
            continue
        }
        $extra = if ($summary.Count -gt 0) { "## 자동 검증 결과`n" + ($summary -join "`n") } else { "" }
        Fail-Gate -Rows $rows -Author $author -Prefix "Gate ${id} ${name} 실패" -DetailText $res.Detail -ExtraDetail $extra
    }
    $firstLine = ("$($res.Detail)" -split "`r?`n" | Select-Object -First 1)
    $summary += "- ${id}단계 ${name}: $($rows[$i].Status) — $firstLine"
}

$detailMd = "## 자동 검증 결과`n" + ($summary -join "`n")
if ($manualBlocks.Count -gt 0) { $detailMd += "`n`n" + ($manualBlocks -join "`n`n") + "`n`n> 🔧 표시된 단계는 자동화 수단이 없어 직접 확인해야 합니다. 확인 후 4단계에 입력하세요." }
Write-Validation -Rows $rows -Author $author -Detail $detailMd
Set-FailCount 0
exit 0
