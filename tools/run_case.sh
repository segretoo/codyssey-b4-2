#!/usr/bin/env bash
# =============================================================================
# run_case.sh - agent-leak-app 한 케이스를 실행하고 증거를 runs/<LABEL>/ 에 저장 (Codyssey B4-2)
#   사용: ./run_case.sh LABEL MEMORY_LIMIT CPU_MAX_OCCUPY MULTI_THREAD_ENABLE [MAXSEC=180] [STALL_SEC=30]
#   예  : ./run_case.sh oom_256 256 100 false 150 30
#   저장: app.stdout(앱 출력) / monitor.log(관제 로그) / monitor_console.log / snapshots.txt(top -H, ps -L) / meta.txt
#   종료: 프로세스 종료 | MAXSEC 초과 | STALL_SEC 동안 앱 출력 없음(교착 의심) 중 먼저 오는 것
#   주의: AGENT_LOG_DIR 안의 기존 파일을 모두 지웁니다(실행마다 독립된 로그). 일반 계정(root 아님)으로 실행하세요.
# =============================================================================
set -u
[ $# -ge 4 ] || { sed -n '2,8p' "$0"; exit 2; }
LABEL=$1; MEM=$2; CPU=$3; THR=$4; MAXSEC=${5:-180}; STALL_SEC=${6:-30}

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
: "${AGENT_HOME:=/home/agent-admin/agent-app}"
: "${AGENT_PORT:=15034}"
: "${AGENT_UPLOAD_DIR:=$AGENT_HOME/upload_files}"
: "${AGENT_KEY_PATH:=$AGENT_HOME/api_keys}"      # 제공 앱은 파일이 아니라 api_keys '폴더'를 기대함 (4-1 트러블슈팅)
: "${AGENT_LOG_DIR:=/var/log/agent-app}"
export AGENT_HOME AGENT_PORT AGENT_UPLOAD_DIR AGENT_KEY_PATH AGENT_LOG_DIR

# 아키텍처에 맞는 바이너리 (직접 지정: APP_BIN=agent-leak-app-arm64 ./run_case.sh ...)
if [ -z "${APP_BIN:-}" ]; then
  case "$(uname -m)" in x86_64) APP_BIN=agent-leak-app-x86 ;; aarch64|arm64) APP_BIN=agent-leak-app-arm64 ;; esac
fi
[ -x "$AGENT_HOME/$APP_BIN" ] || { echo "[ERROR] $AGENT_HOME/$APP_BIN 없음/실행권한 없음"; exit 2; }
PNAME="${APP_BIN:0:15}"          # /proc comm 은 15자로 잘림: 'agent-leak-app-'
MON="${MON:-$DIR/monitor_b42.sh}"
OUT="${OUT_ROOT:-$DIR/runs}/$LABEL"
rm -rf "$OUT"; mkdir -p "$OUT"
rm -f "$AGENT_LOG_DIR"/* 2>/dev/null

export MEMORY_LIMIT=$MEM CPU_MAX_OCCUPY=$CPU MULTI_THREAD_ENABLE=$THR
export AGENT_PROC_REGEX='^agent-leak-app' AGENT_APP_LABEL=agent-leak-app   # monitor.sh 의 프로세스 판별 정규식

cd "$AGENT_HOME"
START=$(date +%s)
"./$APP_BIN" > "$OUT/app.stdout" 2>&1 &
APID=$!
echo "start=$(date '+%F %T') pid=$APID MEMORY_LIMIT=$MEM CPU_MAX_OCCUPY=$CPU MULTI_THREAD_ENABLE=$THR" > "$OUT/meta.txt"

REASON=""
while :; do
  if ! kill -0 "$APID" 2>/dev/null; then REASON="process-exited"; break; fi
  NOW=$(date +%s)
  [ $((NOW - START)) -ge "$MAXSEC" ] && { REASON="maxsec(${MAXSEC}s)"; break; }
  LAST=$(stat -c %Y "$OUT/app.stdout" 2>/dev/null || echo "$NOW")
  [ $((NOW - LAST)) -ge "$STALL_SEC" ] && [ $((NOW - START)) -ge 15 ] && { REASON="stalled(no output ${STALL_SEC}s)"; break; }

  TS=$(date '+%F %T')
  { echo "### $TS"; "$MON"; echo "(exit=$?)"; } >> "$OUT/monitor_console.log" 2>&1
  PIDS=$(pgrep -d, -x "$PNAME"); PIDS=${PIDS:-$APID}
  {
    echo "### $TS  (pids: $PIDS)"
    ps -o pid,ppid,nlwp,stat,pcpu,rss,comm -p "$PIDS" 2>/dev/null
    top -H -b -n2 -d 0.5 -w 160 -p "$PIDS" 2>/dev/null | awk '/^top -/{n++} n==2' | sed -n '1,3p;7,20p'
    ps -L -o pid,lwp,stat,pcpu,rss,wchan:22,comm -p "$PIDS" 2>/dev/null
    echo
  } >> "$OUT/snapshots.txt"
done

END=$(date +%s)
echo "--- 종료 직전 상태 ($(date '+%F %T')) reason=$REASON" >> "$OUT/meta.txt"
if kill -0 "$APID" 2>/dev/null; then
  ps -o user,pid,ppid,stat,etime,args -p "$(pgrep -d, -x "$PNAME")" >> "$OUT/meta.txt" 2>&1
  ps -L -o pid,lwp,stat,pcpu,rss,wchan:22,comm -p "$(pgrep -d, -x "$PNAME")" >> "$OUT/meta.txt" 2>&1
  kill -TERM "$APID" 2>/dev/null; sleep 1; kill -KILL "$APID" 2>/dev/null
fi
wait "$APID" 2>/dev/null; CODE=$?
{ echo "$(date '+%F %T') [post] monitor 재실행(종료 후 헬스체크):"; "$MON"; echo "(exit=$?)"; } >> "$OUT/monitor_console.log" 2>&1
echo "end=$(date '+%F %T') runtime=$((END - START))s exit_code=$CODE reason=$REASON" >> "$OUT/meta.txt"
cp "$AGENT_LOG_DIR"/* "$OUT"/ 2>/dev/null
echo "DONE $LABEL runtime=$((END - START))s exit_code=$CODE reason=$REASON  → $OUT"
