# Claude Code 멀티 세션 모니터
# 여러 개의 Claude Code 세션이 각각 무엇을 하고 있는지를 별도 터미널 창에 표로 띄우고 갱신한다.
#   · 상태(busy/idle/stale) · 세션 제목 · 컨텍스트 사용률 · 지금 쓰는 마지막 툴
#   · 실제 작업 폴더 + git branch · 마지막 지시 · 경과시간 · 작업완료 사운드 알림
#
# 사용법 (새 PowerShell 창에서):
#   powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\tools\session-monitor.ps1"
#   (또는 session-monitor.cmd 더블클릭)
# 종료: Ctrl+C
#
# 참고: 한글이 들어가므로 이 파일은 반드시 UTF-8 BOM 으로 저장해야 한다(PowerShell 5.1 파싱).

param(
    [int]$IntervalSeconds = 3,    # 갱신 주기(초)
    [int]$IdleHideMinutes = 0,    # >0 이면 마지막 활동이 N분 넘은 세션 숨김 (0=프로세스 살아있으면 모두 표시)
    [int]$StaleMinutes    = 15,   # 이 시간 이상 활동 없으면 'stale'로 표시
    [switch]$NoSound              # 작업완료(busy→idle) 사운드 알림 끄기
)

[Console]::OutputEncoding = [System.Text.Encoding]::UTF8

$claudeDir   = Join-Path $env:USERPROFILE ".claude"
$sessionsDir = Join-Path $claudeDir "sessions"
$projectsDir = Join-Path $claudeDir "projects"

# ANSI 컬러 (PowerShell 5 호환: `e 대신 [char]0x1b)
$esc    = [char]0x1b
$green  = "${esc}[38;2;0;200;120m"
$yellow = "${esc}[38;2;230;200;0m"
$orange = "${esc}[38;2;255;150;60m"
$red    = "${esc}[38;2;255;90;90m"
$cyan   = "${esc}[38;2;70;170;180m"
$purple = "${esc}[38;2;170;140;250m"
$dim    = "${esc}[2m"
$bold   = "${esc}[1m"
$white  = "${esc}[38;2;230;230;230m"
$reset  = "${esc}[0m"

function Read-Utf8($path) {
    # UTF-8로 강제 (한글 경로/제목이 콘솔 코드페이지로 깨지지 않도록)
    try { return [System.IO.File]::ReadAllText($path, [System.Text.Encoding]::UTF8) } catch { return $null }
}

function Find-Transcript($sessionId) {
    $p = Join-Path $projectsDir ("C--Users-KMK10072\{0}.jsonl" -f $sessionId)
    if (Test-Path $p) { return $p }
    $hit = Get-ChildItem $projectsDir -Recurse -Filter ("{0}.jsonl" -f $sessionId) -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return $hit.FullName }
    return $null
}

# transcript 끝부분(기본 250줄)을 한 번만 읽어 필요한 정보들을 모두 추출
function Get-SessionMeta($sessionId) {
    $r = @{ Title=$null; LastPrompt=$null; Cwd=$null; CtxPct=$null; LastTool=$null }
    $tpath = Find-Transcript $sessionId
    if (-not $tpath) { return $r }
    $tail = $null
    try { $tail = Get-Content $tpath -Tail 250 -Encoding UTF8 -ErrorAction Stop } catch { return $r }

    for ($i = $tail.Count - 1; $i -ge 0; $i--) {
        $line = $tail[$i]
        if (-not $line) { continue }
        $d = $null
        try { $d = $line | ConvertFrom-Json -ErrorAction Stop } catch { continue }

        if (-not $r.Title -and $d.type -eq 'ai-title')      { $r.Title = $d.aiTitle }
        if (-not $r.LastPrompt -and $d.type -eq 'last-prompt') { $r.LastPrompt = $d.lastPrompt }
        if (-not $r.Cwd -and $d.cwd)                        { $r.Cwd = "$($d.cwd)" }

        if ($d.type -eq 'assistant' -and $d.message) {
            # 컨텍스트 사용률: 가장 최근 assistant usage 기준
            if (-not $r.CtxPct -and $d.message.usage) {
                $u = $d.message.usage
                $used = [long]($u.input_tokens) + [long]($u.cache_read_input_tokens) + [long]($u.cache_creation_input_tokens)
                $win = 200000
                $mid = "$($d.message.model)"
                if ($mid -match '1m|\[1m\]') { $win = 1000000 }
                elseif ($used -gt 200000)    { $win = 1000000 }  # 200k 초과면 1M 컨텍스트 모델
                if ($used -gt 0) {
                    $pct = [math]::Floor($used * 100 / $win)
                    if ($pct -gt 100) { $pct = 100 }
                    $r.CtxPct = $pct
                }
            }
            # 마지막 tool_use 이름
            if (-not $r.LastTool -and $d.message.content) {
                foreach ($c in @($d.message.content)) {
                    if ($c.type -eq 'tool_use') { $r.LastTool = "$($c.name)"; break }
                }
            }
        }
        if ($r.Title -and $r.LastPrompt -and $r.Cwd -and $r.CtxPct -ne $null -and $r.LastTool) { break }
    }
    return $r
}

function Get-GitBranch($cwd) {
    if (-not $cwd -or -not (Test-Path $cwd)) { return $null }
    try {
        $b = git -C $cwd rev-parse --abbrev-ref HEAD 2>$null
        if ($b -and $b -ne 'HEAD') { return "$b".Trim() }
    } catch {}
    return $null
}

function Format-Age([long]$epochMs) {
    if (-not $epochMs) { return "?" }
    $sec = [int]((Get-Date) - [DateTimeOffset]::FromUnixTimeMilliseconds($epochMs).LocalDateTime).TotalSeconds
    if ($sec -lt 0)  { $sec = 0 }
    if ($sec -lt 60) { return "${sec}초 전" }
    $min = [int]($sec / 60)
    if ($min -lt 60) { return "${min}분 전" }
    $hr = [int]($min / 60)
    if ($hr -lt 24)  { return "${hr}시간 전" }
    return ("{0}일 전" -f [int]($hr / 24))
}

function Shorten([string]$s, [int]$max) {
    if (-not $s) { return "" }
    $s = ($s -replace '\s+', ' ').Trim()
    if ($s.Length -le $max) { return $s }
    return $s.Substring(0, $max - 1) + "…"
}

function Short-Dir([string]$cwd) {
    if (-not $cwd) { return "?" }
    $parts = $cwd -split '[\\/]' | Where-Object { $_ -ne "" }
    if ($parts.Count -ge 2) { return ($parts[-2] + "\" + $parts[-1]) }
    if ($parts.Count -ge 1) { return $parts[-1] }
    return $cwd
}

# 컨텍스트 % 색상
function Ctx-Color([int]$pct) {
    if ($pct -ge 90) { return $red }
    if ($pct -ge 70) { return $orange }
    if ($pct -ge 50) { return $yellow }
    return $green
}

try { $host.UI.RawUI.WindowTitle = "Claude 세션 모니터" } catch {}

# busy -> idle 전환(작업 완료) 감지를 위해 직전 상태 보관
$prevStatus = @{}

while ($true) {
    $rows = @()
    $files = @()
    try { $files = Get-ChildItem $sessionsDir -Filter *.json -ErrorAction Stop } catch {}

    foreach ($f in $files) {
        $j = $null
        try { $j = (Read-Utf8 $f.FullName) | ConvertFrom-Json } catch {}
        if (-not $j) { continue }
        if ($j.kind -and $j.kind -ne "interactive") { continue }

        $alive = $false
        if ($j.pid) { if (Get-Process -Id ([int]$j.pid) -ErrorAction SilentlyContinue) { $alive = $true } }
        if (-not $alive) { continue }

        $ageSec = 99999999
        if ($j.updatedAt) { $ageSec = [int]((Get-Date) - [DateTimeOffset]::FromUnixTimeMilliseconds([long]$j.updatedAt).LocalDateTime).TotalSeconds }
        if ($IdleHideMinutes -gt 0 -and $ageSec -gt ($IdleHideMinutes * 60)) { continue }

        $meta = Get-SessionMeta $j.sessionId
        $realCwd = if ($meta.Cwd) { $meta.Cwd } else { "$($j.cwd)" }

        # 상태 판정: busy / idle / stale
        $rawStatus = "$($j.status)"
        $state = $rawStatus
        if ($rawStatus -ne 'busy' -and $ageSec -ge ($StaleMinutes * 60)) { $state = 'stale' }

        $rows += [pscustomobject]@{
            Pid        = [int]$j.pid
            Raw        = $rawStatus
            State      = $state
            Cwd        = $realCwd
            Branch     = (Get-GitBranch $realCwd)
            Title      = if ($meta.Title) { $meta.Title } else { "(제목 없음)" }
            LastPrompt = $meta.LastPrompt
            CtxPct     = $meta.CtxPct
            LastTool   = $meta.LastTool
            Updated    = [long]$j.updatedAt
            AgeSec     = $ageSec
        }
    }

    # 작업완료 알림: 직전 busy -> 현재 busy 아님
    if (-not $NoSound) {
        foreach ($r in $rows) {
            if ($prevStatus[$r.Pid] -eq 'busy' -and $r.Raw -ne 'busy') {
                try { [System.Media.SystemSounds]::Asterisk.Play() } catch {}
            }
        }
    }
    $newPrev = @{}
    foreach ($r in $rows) { $newPrev[$r.Pid] = $r.Raw }
    $prevStatus = $newPrev

    # 정렬: busy 먼저, 그다음 최근 활동
    $rows = $rows | Sort-Object @{ Expression = { if ($_.Raw -eq 'busy') { 0 } else { 1 } } }, AgeSec

    Clear-Host
    $now  = (Get-Date).ToString("HH:mm:ss")
    $busy = ($rows | Where-Object { $_.Raw -eq 'busy' }).Count
    $stale= ($rows | Where-Object { $_.State -eq 'stale' }).Count
    Write-Host ("{0}{1} Claude 세션 모니터{2} {3}· {4} · {5}초 갱신 · Ctrl+C 종료{6}" -f $bold,$white,$reset,$dim,$now,$IntervalSeconds,$reset)
    Write-Host ("{0}{1}{2}" -f $dim, ("─" * 88), $reset)

    if ($rows.Count -eq 0) {
        Write-Host ("{0}  활성 세션이 없습니다.{1}" -f $dim, $reset)
    } else {
        foreach ($r in $rows) {
            switch ($r.State) {
                'busy'  { $dot = "${green}●${reset}";  $st = "${green}busy ${reset}" }
                'stale' { $dot = "${dim}◌${reset}";    $st = "${dim}stale${reset}" }
                default { $dot = "${cyan}○${reset}";    $st = "${cyan}idle ${reset}" }
            }
            $titleCol = "{0}{1,-36}{2}" -f $white, (Shorten $r.Title 36), $reset

            # 우측 정보: 컨텍스트% · 툴 · 경과
            $ctxStr = ""
            if ($r.CtxPct -ne $null) { $ctxStr = "{0}{1,3}%{2}" -f (Ctx-Color $r.CtxPct), $r.CtxPct, $reset } else { $ctxStr = "{0}  -- {1}" -f $dim, $reset }
            $toolStr = if ($r.LastTool) { "{0}⚒ {1,-9}{2}" -f $purple, (Shorten $r.LastTool 9), $reset } else { "{0}{1,-11}{2}" -f $dim, "", $reset }
            $ageStr  = "{0}{1,8}{2}" -f $dim, (Format-Age $r.Updated), $reset

            Write-Host (" {0} {1}  {2}  {3}  {4}  {5}" -f $dot, $st, $titleCol, $ctxStr, $toolStr, $ageStr)

            # 둘째 줄: 폴더@branch  └ 마지막 지시  (ANSI 없이 길이 자른 뒤 색칠)
            $loc = Short-Dir $r.Cwd
            if ($r.Branch) { $loc = "$loc@$($r.Branch)" }
            $locCol = "{0}{1}{2}" -f $cyan, (Shorten $loc 22), $reset
            $promptCol = if ($r.LastPrompt) { "{0}└ {1}{2}" -f $dim, (Shorten $r.LastPrompt 56), $reset } else { "" }
            Write-Host ("       {0}  {1}" -f $locCol, $promptCol)
        }
        Write-Host ("{0}{1}{2}" -f $dim, ("─" * 88), $reset)
        Write-Host ("{0}  활성 {1} · {2}busy {3}{4} · idle {5} · stale {6}{7}" -f $dim, $rows.Count, $green, $busy, $reset, ($rows.Count - $busy - $stale), $stale, $reset)
    }

    Start-Sleep -Seconds $IntervalSeconds
}
