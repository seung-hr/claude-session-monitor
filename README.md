# Claude Session Monitor

여러 개의 [Claude Code](https://claude.com/claude-code) 세션을 동시에 띄워 작업할 때, **각 세션이 지금 무엇을 하고 있는지**를 별도 터미널 창에 라이브 표로 보여주는 PowerShell 대시보드입니다. (Windows)

추가 토큰을 쓰지 않고, `~/.claude` 의 로컬 세션 메타데이터와 transcript만 읽어 동작합니다.

## 보여주는 것

```
 Claude 세션 모니터 · 15:16:02 · 2초 갱신 · Ctrl+C 종료
 ────────────────────────────────────────────────────────────────────
 ● busy   Claude Code 상태 프롬프트 적용 문제        31%  ⚒ Bash       6분 전
        .claude\statusline@main  └ 이것도 git에 push할건데 부족한것같거든...
 ● busy   관리자 권한 설정 및 인원 관리 통합            21%  ⚒ Write     16분 전
        HRIS\web@master  └ CCFM HRIS 이어서 할게...
 ◌ stale  재발방지대책 글로벌 claudemd 지침 제안        68%  ⚒ WebSearch  1일 전
        Users\KMK10072  └ UX-UI 작업할때 star많이받은 스킬있는지 확인해줘.
 ────────────────────────────────────────────────────────────────────
  활성 6 · busy 2 · idle 0 · stale 4
```

| 열 | 설명 |
|----|------|
| **상태** | `● busy` 작업 중 · `○ idle` 대기 · `◌ stale` 오래 미사용 |
| **제목** | Claude가 자동 생성한 세션 제목 |
| **컨텍스트 %** | 그 세션의 컨텍스트 사용률 (색상: 녹<50 / 노≥50 / 주≥70 / 적≥90) |
| **⚒ 툴** | 마지막으로 사용한 도구 (Bash / Edit / WebSearch …) |
| **폴더@branch** | 실제 작업 폴더와 git 브랜치 |
| **└ 마지막 지시** | 그 세션에 마지막으로 시킨 내용 |
| **경과시간** | 마지막 활동 이후 경과 |

세션이 **작업을 끝내면(busy→idle) 소리로 알림**을 줍니다.

## 설치 / 실행

1. 이 저장소를 `~/.claude/tools/` 에 클론:
   ```powershell
   git clone <repo-url> "$env:USERPROFILE\.claude\tools"
   ```
   (이미 `~/.claude/tools` 가 있으면 그 안에 `session-monitor.ps1` / `.cmd` 만 두면 됩니다.)
2. **`session-monitor.cmd` 더블클릭** — 새 창에 모니터가 뜹니다.
   - 또는: `powershell -NoProfile -ExecutionPolicy Bypass -File "$env:USERPROFILE\.claude\tools\session-monitor.ps1"`
3. 종료: 그 창에서 **Ctrl+C**.

## 옵션

| 옵션 | 기본 | 설명 |
|------|------|------|
| `-IntervalSeconds <n>` | 3 | 갱신 주기(초) |
| `-StaleMinutes <n>` | 15 | 이 시간 이상 활동 없으면 `stale` 표시 |
| `-IdleHideMinutes <n>` | 0 | N분 넘게 안 쓴 세션 숨김 (0=프로세스 살아있으면 모두 표시) |
| `-NoSound` | off | 작업완료 사운드 알림 끄기 |

예: `session-monitor.cmd -StaleMinutes 30 -IntervalSeconds 5`

## 동작 방식

- `~/.claude/sessions/<PID>.json` — 살아있는 세션 목록 · busy/idle · 시작 폴더 · 갱신시각
- `~/.claude/projects/.../<sessionId>.jsonl` (transcript 끝부분만) — 제목 · 마지막 지시 · 실제 cwd · 컨텍스트 사용량 · 마지막 툴
- 프로세스가 살아있는 세션만 표시(`Get-Process`)

## 주의 (Windows / 한글)

- `session-monitor.ps1` 은 한글이 포함되어 **UTF-8 BOM** 으로 저장돼야 합니다(PowerShell 5.1 파싱). 직접 편집 후 깨지면 BOM으로 재저장하세요.

## 참고

비슷한 도구들에서 기능 아이디어를 참고했습니다: [ccusage](https://github.com/ryoppippi/ccusage) · [claude-squad](https://github.com/smtg-ai/claude-squad) · [Claude-Code-Usage-Monitor](https://github.com/Maciek-roboblog/Claude-Code-Usage-Monitor) · [ccmanager](https://github.com/kbwo/ccmanager) · [claude-code-dashboard](https://github.com/Stargx/claude-code-dashboard).
