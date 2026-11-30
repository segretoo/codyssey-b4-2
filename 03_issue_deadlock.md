# [Bug] 멀티스레드 환경에서 교착상태(Deadlock) 발생으로 프로세스 무응답

> **Labels**: `bug`, `deadlock`, `multi-thread`, `agent-leak-app`
> 측정 환경: Ubuntu 24.04.5 LTS (x86_64, kernel 6.18.44) · 2 vCPU / 8GB RAM · 일반 계정 `agent-admin` · 바이너리 `agent-leak-app-x86`
> 관제 도구: B4-1 `monitor.sh` 복사본(`tools/monitor_b42.sh`) · 케이스 실행기 `tools/run_case.sh`
> 원본 증거: `evidence/runs/dl_before`, `evidence/runs/dl_after`, `evidence/runs/dl_512_100_t`

## 1. Description (현상 설명)

`MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`, `MULTI_THREAD_ENABLE=true`로 실행하면 Boot Sequence는 통과(`[ THREAD ] Concurrency: True [ WARNING ]`)하고 `>>> SYSTEM WARNING: POTENTIAL DEADLOCK IN CONCURRENT MODE.`가 출력됩니다. 실행 9초 시점(07:37:32)에 **두 워커 스레드가 서로 상대의 자원을 기다리는 `WAITING … (Status: BLOCKED)` 로그를 마지막으로 앱 출력이 완전히 멈추고**, 이후 90초 동안 프로세스는 종료되지 않은 채 응답이 없었습니다.

- **언제/조건**: 메모리 한도가 257 이상, `CPU_MAX_OCCUPY`가 50 이하(앞선 두 장애가 일어나지 않는 설정)에서 `MULTI_THREAD_ENABLE=true`일 때, 실행 직후 약 7초 내 발생
- **증상 요약**: PID 생존 · 포트 15034 LISTEN 유지 · CPU 0% · RSS 19.8MB 고정 · 앱 로그 정지
- **재현 빈도**: 1회 실행에서 즉시 발생 (같은 설정으로 `MULTI_THREAD_ENABLE=false`를 주면 발생하지 않음)

### 재현 방법

```bash
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 \
       AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files \
       AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=50 MULTI_THREAD_ENABLE=true
cd $AGENT_HOME && ./agent-leak-app-x86          # 로그가 멈춘 뒤에도 종료되지 않음 (Ctrl+C로 종료)
# 증거 수집까지 한 번에(90초 무출력 시 종료): tools/run_case.sh dl_before 512 50 true 160 90
```

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로세스 존재 증거 (`ps -o`, 종료 직전, `evidence/runs/dl_before/meta.txt`)

```
USER       PID  PPID STAT     ELAPSED COMMAND
agent-a+ 24533 24528 S          01:39 ./agent-leak-app-x86
agent-a+ 24556 24533 SNl        01:38 ./agent-leak-app-x86
```

실행 후 1분 39초가 지나도 PID가 살아 있습니다. (미션 예시의 `ps -ef | grep agent` 대신 같은 정보를 출력하는 `ps -o`를 사용했습니다.)

### 2-2. CPU/메모리 정체 증거 (`monitor.log` · `top -H` · `ps -L`)

```
[2026-11-13 07:37:28] PID:24533 CPU:0.5% MEM:6.4% DISK_USED:32% PCPU:0.0% RSS:19.7MB THREADS:2 PROCS:2
[2026-11-13 07:37:59] PID:24533 CPU:0.0% MEM:6.4% DISK_USED:32% PCPU:0.0% RSS:19.8MB THREADS:4 PROCS:2
[2026-11-13 07:38:25] PID:24533 CPU:1.5% MEM:6.4% DISK_USED:32% PCPU:0.0% RSS:19.8MB THREADS:4 PROCS:2
[2026-11-13 07:39:01] PID:24533 CPU:0.5% MEM:6.4% DISK_USED:32% PCPU:0.0% RSS:19.8MB THREADS:4 PROCS:2
```

- 워커가 시작된 뒤 `THREADS`가 2 → 4로 늘어난 이후 약 1분 반 동안 `PCPU 0.0%`, `RSS 19.8MB`로 **변화가 없습니다.**

```
  PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
24533 agent-a+  20   0    2940   2232   1976 S   0.0   0.0   0:00.07 agent-leak-app-
24556 agent-a+  30  10  170232  18004   9540 S   0.0   0.2   0:00.05 agent-leak-app-
24757 agent-a+  30  10  170232  18004   9540 S   0.0   0.2   0:00.00 agent-leak-app-
24758 agent-a+  30  10  170232  18004   9540 S   0.0   0.2   0:00.00 agent-leak-app-
```

(`top -H`, 07:38:14 스냅샷. 워커 스레드가 생긴 07:37:29 스냅샷부터 마지막 07:39:00 스냅샷까지 `TIME+`가 같습니다: PID 24556 `0:00.05`, 24757 `0:00.00`.)

```
  PID   LWP STAT %CPU   RSS WCHAN                  COMMAND
24533 24533 S     0.0  2232 do_wait                agent-leak-app-
24556 24556 SNl   0.0 18004 futex_do_wait          agent-leak-app-
24556 24757 SNl   0.0 18004 futex_do_wait          agent-leak-app-
24556 24758 SNl   0.0 18004 futex_do_wait          agent-leak-app-
```

(`ps -L`, 종료 직전. **자식 프로세스의 스레드 3개가 모두 `futex_do_wait`** 에서 잠들어 있고 CPU를 쓰지 않습니다.)

![자원 대기 그래프와 CPU 정체](evidence/charts/03_deadlock.png)

### 2-3. 프로그램 로그의 마지막 기록 (`evidence/runs/dl_before/app.stdout`)

```
2026-11-13 07:37:30,555 [INFO] [Worker-Thread-1] Process Started. Attempting to lock [Shared_Memory_A]...
2026-11-13 07:37:30,555 [INFO] [AgentWorker][Worker-Thread-1] LOCK ACQUIRED: [Shared_Memory_A]. (Holding...)
2026-11-13 07:37:30,556 [INFO] [AgentWorker][Worker-Thread-2] Process Started. Attempting to lock [Socket_Pool_B]...
2026-11-13 07:37:30,556 [INFO] [AgentWorker][Worker-Thread-2] LOCK ACQUIRED: [Socket_Pool_B]. (Holding...)
2026-11-13 07:37:32,566 [INFO] [AgentWorker][Worker-Thread-1] Need resource [Socket_Pool_B] to finish job.
2026-11-13 07:37:32,566 [INFO] [AgentWorker][Worker-Thread-2] Need resource [Shared_Memory_A] to write logs.
2026-11-13 07:37:32,567 [INFO] [AgentWorker][Worker-Thread-2] WAITING for [Shared_Memory_A]... (Status: BLOCKED)
2026-11-13 07:37:32,566 [INFO] [AgentWorker][Worker-Thread-1] WAITING for [Socket_Pool_B]... (Status: BLOCKED)
```

마지막 로그(07:37:32)부터 측정 종료(07:39:03)까지 **90초 이상 새 로그가 없습니다.**

### 2-4. 관제 도구가 놓친 점 (B4-1 monitor.sh 연결)

교착 구간 49회 샘플에서 4-1 헬스체크는 **모두 정상**으로 판정했습니다.

```
Checking process 'agent-leak-app'... [OK] (PID: 24533)
Checking port 15034... [OK]
(exit=0)
```

프로세스가 살아 있고 포트도 LISTEN 상태이므로 PID/포트만 보는 헬스체크로는 교착상태를 감지할 수 없습니다.

## 3. Root Cause Analysis (원인 분석)

**교착 시나리오** — 로그 시각을 근거로 재구성한 순서입니다.

| 시각 | Worker-Thread-1 | Worker-Thread-2 |
|---|---|---|
| 07:37:30.555 | `[Shared_Memory_A]` 락 획득 | |
| 07:37:30.556 | | `[Socket_Pool_B]` 락 획득 |
| 07:37:32.566 | `[Socket_Pool_B]`가 필요 → 대기 | `[Shared_Memory_A]`가 필요 → 대기 |
| 이후 | 영구 BLOCKED | 영구 BLOCKED |

각자 한 자원을 쥔 채 2초 뒤 상대 자원을 요구했고, 둘 다 풀어 주지 않아 영원히 진행하지 못합니다.

**교착 4대 조건과의 대응**

| 조건 | 이 사례에서의 근거 |
|---|---|
| 상호 배제 | `Shared_Memory_A`, `Socket_Pool_B`는 한 번에 한 스레드만 `LOCK ACQUIRED` (`Strict resource locking is enabled`) |
| 점유 대기 | Thread-1은 A를 쥔 채 B를 대기, Thread-2는 B를 쥔 채 A를 대기 |
| 비선점 | 90초 이상 BLOCKED가 이어져도 누구의 락도 강제로 회수되지 않음 (타임아웃 없음) |
| 순환 대기 | Thread-1 → B(Thread-2 보유) → A(Thread-1 보유) → 다시 Thread-1 |

**시스템 도구가 가리키는 상태** — 모든 스레드의 WCHAN이 `futex_do_wait`이고 CPU 시간(`TIME+`)이 전혀 늘지 않았습니다. 락을 얻으려고 CPU를 소모하며 도는 **스핀(라이브락)이 아니라, 락이 풀리기를 잠든 채 기다리는 블로킹 대기**입니다. 그래서 `top`에서는 CPU가 0%로 보이고 프로세스는 죽지도 않아, 메모리 누수나 CPU 과점유와 달리 시스템 지표가 조용한 채로 서비스만 멈춥니다. (스레드 3개를 "메인 + 워커 2개"로 대응시킨 것은 로그와 스레드 수를 근거로 한 추정입니다.)

## 4. Workaround & Verification (조치 및 검증)

**조치 내용** — `MULTI_THREAD_ENABLE`만 `true`에서 `false`로 바꾸고 나머지(`MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=50`)는 그대로 새로 실행했습니다.

| 구분 | MULTI_THREAD_ENABLE | 결과 | 관측 시간 | BLOCKED 로그 |
|---|---|---|---|---|
| Before | true | **교착**: 앱 로그 정지, PID 생존, CPU 0% | 99초 (90초 무출력 후 종료) | 2건 |
| After | false | **정상 동작**: 로그가 계속 갱신 | 90초 (관측 종료) | **0건** |

After 구간에서는 시작 시 `[Scheduler]`의 `Thread-A/B/C` 작업 로그가 모두 `Task Completed (100%)`로 끝났고, 이후 90초 동안 로그가 계속 출력됐습니다 (`evidence/runs/dl_after/app.stdout`).

**결과 확인 (Before & After)**

- 교착이 재현되는 조건이 따로 있습니다. 같은 `MULTI_THREAD_ENABLE=true`여도 `CPU_MAX_OCCUPY=100`이면 교착에 도달하기 전에 CPU 장애로 종료됩니다(`evidence/runs/dl_512_100_t`, 24초, 부하 53.39%). `MEMORY_LIMIT=256`이면 메모리 장애가 먼저 납니다(`evidence/runs/dl_256_100_t`, 33초). 교착은 앞선 두 장애가 해소된 뒤에 드러납니다.
- 정리하면 `MULTI_THREAD_ENABLE=false`는 락 경쟁 자체를 없애는 **임시 조치**입니다. 동시성이 필요한 기능은 포기됩니다.

**근본적 해결을 위한 제안**

1. **락 획득 순서 통일**: 모든 스레드가 항상 `A → B` 순서로만 락을 잡게 하면 순환 대기가 사라집니다 (가장 확실한 해결)
2. **타임아웃이 있는 락 시도**: `acquire(timeout=…)`로 실패 시 보유한 락을 풀고 재시도 (비선점 조건 해소)
3. **락 범위 축소/통합**: 두 자원을 하나의 락으로 묶거나, 락을 오래 쥔 채 다른 락을 요구하는 구조 제거
4. **관제 개선**: PID/포트 외에 **앱 로그 무갱신 시간**(예: 30초 이상 변화 없음)과 `ps -L`의 스레드 상태를 헬스체크에 추가
