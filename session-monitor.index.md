# session-monitor 색인
updated: 2026-06-26
purpose: 여러 Claude Code 세션의 현황을 별도 터미널 창에 라이브 표로 띄우는 PowerShell 대시보드 (상태·제목·컨텍스트%·마지막툴·폴더@branch·마지막지시·경과시간·작업완료 사운드 알림)

## 파일
| 파일 | 역할 |
|------|------|
| `session-monitor.ps1` | 본체. 무한 루프로 N초마다 세션 스캔 후 표 렌더 (**반드시 UTF-8 BOM 저장** — PS5.1 한글 파싱) |
| `session-monitor.cmd` | 더블클릭 런처. 새 창에서 ps1 실행 (chcp 65001) |

## 데이터 소스
| 정보 | 출처 |
|------|------|
| pid·cwd(시작위치)·status(busy/idle)·updatedAt | `~/.claude/sessions/<PID>.json` |
| 세션 제목 | transcript `{"type":"ai-title","aiTitle":...}` |
| 마지막 지시 | transcript `{"type":"last-prompt","lastPrompt":...}` |
| 실제 작업 폴더 | transcript 메시지의 `cwd` (최근값) |
| 컨텍스트 % | transcript 최근 assistant `message.usage` 합(input+cache_read+cache_creation) / 윈도우(200k, 사용량>200k면 1M) |
| 마지막 툴 | transcript 최근 assistant content의 `tool_use.name` |
| git branch | 작업 폴더에서 `git rev-parse --abbrev-ref HEAD` |
| 살아있는 세션 | `Get-Process -Id pid` 존재 여부 |

## 구조 맵 (session-monitor.ps1)
| 구분 | 식별자 | 역할 |
|------|--------|------|
| param | `$IntervalSeconds`(3) `$IdleHideMinutes`(0) `$StaleMinutes`(15) `-NoSound` | 실행 옵션 |
| func | `Read-Utf8` | 파일 UTF-8 강제 읽기 |
| func | `Find-Transcript` | sessionId → jsonl 경로 |
| func | `Get-SessionMeta` | transcript 끝 250줄 1회 파싱 → Title/LastPrompt/Cwd/CtxPct/LastTool (역순, 다 모이면 break) |
| func | `Get-GitBranch` | cwd의 현재 브랜치 |
| func | `Format-Age` / `Shorten` / `Short-Dir` / `Ctx-Color` | 표시 헬퍼 |
| state | `$prevStatus` (루프 밖) | busy→idle 전환 감지(작업완료 알림)용 직전 상태 |
| loop | `while($true)` | 스캔 → 알림 → busy 우선 정렬 → Clear-Host 렌더 → Sleep |

## 표시 레이아웃 (세션당 2줄)
- 1줄: `● 상태  제목(36)  컨텍스트%  ⚒ 툴  경과시간`
- 2줄: `   폴더@branch  └ 마지막지시`
- 상태색: busy=green● / idle=cyan○ / stale=dim◌ (StaleMinutes 경과)
- 컨텍스트색: <50 green / ≥50 yellow / ≥70 orange / ≥90 red

## 레퍼런스 (기능 영감)
ccusage(토큰/5h), Usage-Monitor(burn/stale 색), claude-squad(branch), ccmanager(완료 훅/알림), Stargx dashboard(상태배지/마지막툴)

## 수정 가이드
- 컬럼/폭/색 → `while` 루프 안 `Write-Host` 라인.
- 갱신주기 → `-IntervalSeconds 5` / stale 기준 → `-StaleMinutes 30` / 알림 끄기 → `-NoSound`.
- 컨텍스트 윈도우 판정 → `Get-SessionMeta` 의 `$win` 로직.
- 미구현 후보(레퍼런스 기반): 5h 누적 토큰·비용, burn rate 잔여시간 예측, Windows 토스트(BurntToast), 모바일/웹 뷰.
- 한글 깨지면 → UTF-8 **BOM**(EF BB BF) 확인. 재저장: `$c=[IO.File]::ReadAllText($p,[Text.Encoding]::UTF8); [IO.File]::WriteAllText($p,$c,(New-Object Text.UTF8Encoding $true))`
