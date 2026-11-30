# [Bug] Memory Leak(OOM) - MEMORY_LIMIT=256에서 33초 만에 MemoryGuard가 프로세스를 강제 종료

> **Labels**: `bug`, `memory-leak`, `agent-leak-app`
> 측정 환경: Ubuntu 24.04.5 LTS (x86_64, kernel 6.18.44) · 2 vCPU / 8GB RAM · 일반 계정 `agent-admin` · 바이너리 `agent-leak-app-x86`
> 관제 도구: B4-1 `monitor.sh` 복사본(`tools/monitor_b42.sh`, 프로세스 RSS 항목만 추가) · 케이스 실행기 `tools/run_case.sh`
> 원본 증거: `evidence/runs/oom_128`, `oom_128_rerun`, `oom_256`, `dl_256_100_t`, `cpu_50` (OOM 재현 실행은 모두 `MULTI_THREAD_ENABLE=false`, 단 `dl_256_100_t`만 `true`)

## 1. Description (현상 설명)

`agent-leak-app`을 `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`로 실행하면 Boot Sequence는 모두 `[OK]`로 통과하고 `Agent READY`까지 출력됩니다. 그 뒤 약 3초마다 힙이 25MB씩 늘어나다가 **실행 33초 만에** `MemoryGuard`가 프로세스를 종료합니다. 종료 시 bash는 `Killed`를 출력하고 종료 코드는 `137`(=128+9, SIGKILL)입니다.

- **언제**: 실행 직후부터 선형으로 증가, 힙이 `MEMORY_LIMIT` 이상이 되는 순간 종료 (한도 256MB → 33초, 한도 128MB → 18초)
- **조건**: 시작 시 점검 화면에 `[ MEMORY ] Limit: 256MB [ WARNING: Recommend Over 256MB ]`가 표시되는 설정(`MEMORY_LIMIT` ≤ 256)에서 발생
- **재현 빈도**: 256MB 설정 2회 실행 모두 33초에 종료(`oom_256`, 멀티스레드 옵션만 다른 `dl_256_100_t`), 128MB 설정 2회 실행 모두 18초에 종료(`oom_128`, `oom_128_rerun`)

### 재현 방법

```bash
# 일반 계정(agent-admin)으로 실행. 환경 변수는 4-1 setup_server.sh 기준
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 \
       AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files \
       AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
cd $AGENT_HOME && ./agent-leak-app-x86          # 약 33초 뒤 종료
# 증거 수집까지 한 번에: tools/run_case.sh oom_256 256 100 false 150 30
```

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로그램 실행 로그 (핵심 구간, `evidence/runs/oom_256/app.stdout`)

```
 [ MEMORY ] Limit: 256MB [ WARNING: Recommend Over 256MB ]
2026-11-13 07:21:02,682 [INFO] [MemoryWorker] Current Heap: 25MB
2026-11-13 07:21:05,715 [INFO] [MemoryWorker] Current Heap: 50MB
2026-11-13 07:21:11,819 [INFO] [MemoryWorker] Current Heap: 100MB
2026-11-13 07:21:17,892 [INFO] [MemoryWorker] Current Heap: 150MB
2026-11-13 07:21:30,031 [INFO] [MemoryWorker] Current Heap: 250MB
2026-11-13 07:21:33,069 [INFO] [MemoryWorker] Current Heap: 275MB
2026-11-13 07:21:33,070 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-11-13 07:21:33,070 [CRITICAL] [MemoryGuard] Self-terminating process 1318 to prevent system instability.
```

> 참고: 미션 문서 예시의 `SELF-TERMINATED` 문구는 이 바이너리 출력에 없었고, 위 `Self-terminating process …` 로그가 실제 종료 근거입니다.

### 2-2. monitor.sh 관제 로그 (`evidence/runs/oom_256/monitor.log`)

`PCPU`/`RSS`/`THREADS`/`PROCS`는 B4-1 로그 포맷 뒤에 덧붙인 항목입니다. `RSS`는 앱의 부모+자식 프로세스 합산값입니다.

```
[2026-11-13 07:21:02] PID:1295 CPU:0.5% MEM:6.3% DISK_USED:32% PCPU:0.0% RSS:19.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:04] PID:1295 CPU:1.0% MEM:6.6% DISK_USED:32% PCPU:0.0% RSS:44.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:13] PID:1295 CPU:0.5% MEM:7.6% DISK_USED:32% PCPU:0.0% RSS:119.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:20] PID:1295 CPU:0.5% MEM:8.1% DISK_USED:32% PCPU:0.0% RSS:169.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:27] PID:1295 CPU:2.0% MEM:9.0% DISK_USED:32% PCPU:3.0% RSS:244.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:30] PID:1295 CPU:1.5% MEM:9.4% DISK_USED:32% PCPU:1.0% RSS:269.8MB THREADS:2 PROCS:2
[2026-11-13 07:21:33] HEALTH_FAIL: process=DOWN port=DOWN
```

| 항목 | 시작 | 종료 직전 | 해석 |
|---|---|---|---|
| 프로세스 RSS | 19.8MB | 269.8MB | **약 8.2MB/초로 선형 증가** (250MB / 30.4초) |
| 프로세스 CPU (PCPU) | 0% | 최대 3% | CPU는 안정적, 병목은 메모리 |
| 시스템 MEM | 6.3% | 9.4% | 8GB 중 3%만 증가 → 시스템 전체는 여유 |

![RSS 증가와 한도별 종료 시점](evidence/charts/01_oom_rss.png)

### 2-3. 시스템 도구 출력 (`top`, 종료 3초 전, `evidence/runs/oom_256/snapshots.txt`)

```
  PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
 1295 agent-a+  20   0    2940   2228   1972 S   0.0   0.0   0:00.09 agent-leak-app-
 1318 agent-a+  30  10  254228 248440   9600 S   0.0   3.0   0:00.25 agent-leak-app-
```

- 앱은 **부모(PID 1295, RES 2.2MB 고정)와 자식(PID 1318)** 으로 구성되고, 메모리를 쓰는 쪽은 자식입니다. 앱 로그의 `Self-terminating process 1318`도 자식 PID입니다.
- 자식은 `NI 10`(우선순위 낮춤)으로 실행됩니다. 앱 로그에도 `[SafetyGuard] Process priority lowered (nice=10).`가 남습니다.

## 3. Root Cause Analysis (원인 분석)

**현상 분석** — `MemoryWorker`가 만든 데이터가 해제되지 않고 쌓이는 **메모리 누수 패턴**입니다. 힙 로그(25MB 단위)와 OS가 본 RSS가 같은 속도로 단조 증가하며, 감소 구간이 한 번도 없습니다. (소스 코드와 내부 구현은 미션 규칙상 확인하지 않았고, 관측된 증가 패턴으로 추론한 결론입니다.)

**시스템 동작** — 힙이 `MEMORY_LIMIT`에 도달(275MB ≥ 256MB)하자 앱 내부 `MemoryGuard`가 `Self-terminating`을 기록하고 프로세스를 종료했습니다. 같은 시점 시스템 전체 메모리 사용률은 9.4%뿐이었으므로 **커널 OOM Killer가 아니라 앱 자체 보호 정책에 의한 종료**로 판단합니다. 한도를 128MB로 낮추면 18초에 종료되어, 종료 시점이 한도에 비례함도 확인했습니다.

**OS 원리** — 프로세스의 물리 메모리 점유량(RSS)이 계속 늘면 다른 프로세스가 쓸 수 있는 가용 메모리가 줄고, 가용 메모리가 바닥나면 스왑 또는 커널 OOM Killer가 개입해 서비스 전체가 영향을 받습니다. 이 앱은 그 전에 스스로 종료하도록 상한(`MEMORY_LIMIT`)을 둔 구조입니다.

**관제 관점의 발견 (B4-1 monitor.sh와 연결)** — 4-1 원본 `monitor.sh`만으로는 이 장애를 놓칠 뻔했습니다.

| 4-1 원본 동작 | 4-2에서의 문제 | 조치 |
|---|---|---|
| `MEM`은 시스템 전체 기준 | 8GB 환경에서 256MB 누수는 3%p 증가에 그쳐 `MEM > 10%` 경고가 종료 직전까지 한 번도 안 울림 (최대 9.4%) | 프로세스 RSS(MB)를 로그에 추가 |
| 첫 번째 매칭 PID만 사용 | 부모 프로세스(RSS 2.2MB)만 측정되어 증가가 보이지 않음 | 자손 프로세스를 합산 |
| cron 1분 주기 | 종료까지 33초라 cron으로는 샘플이 0~1개 | 약 2초 간격 루프로 측정 |

## 4. Workaround & Verification (조치 및 검증)

**조치 내용** — 환경 변수 `MEMORY_LIMIT`을 조정하며 각각 새로 실행해 비교했습니다. (`tools/run_case.sh`)

| 실행 | MEMORY_LIMIT | CPU_MAX_OCCUPY | 결과 | 종료 시점(로그 기준) | 종료 시 힙 |
|---|---|---|---|---|---|
| Before 1 | 128 | 100 | `MemoryGuard` 종료 (exit 137) | **18초** | 150MB ≥ 128MB |
| Before 2 | 256 | 100 | `MemoryGuard` 종료 (exit 137) | **33초** | 275MB ≥ 256MB |
| After | 512 | 50 | **종료 없음** (120초 관측) | - | 525MB에서 `cleanup` 후 50MB로 감소, 반복 |

After 구간의 앱 로그 (`evidence/runs/cpu_50/app.stdout`):

```
2026-11-13 07:26:36,722 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-11-13 07:26:44,824 [INFO] [MemoryWorker] Current Heap: 50MB
```

**결과 확인 (Before & After)**

- 한도 상향만으로 생존 시간이 늘어납니다: 128MB → 256MB에서 **18초 → 33초(+15초, +83%)**. 단, 증가 속도(약 8MB/초)는 그대로여서 누수 자체가 고쳐진 것은 아닙니다.
- `MEMORY_LIMIT`을 512로 올리고 CPU 설정까지 권장 범위(50 이하)로 맞추면 한도(512MB)에 닿았을 때 종료되지 않고 `cleanup`이 동작하는 톱니 패턴이 됩니다 (그래프 오른쪽).
- 주의: `MEMORY_LIMIT`을 257 이상으로만 올리고 `CPU_MAX_OCCUPY`를 100으로 두면 메모리 장애 대신 **CPU 장애**가 먼저 드러납니다 (→ CPU 과점유 이슈 참고). 이 앱은 메모리 → CPU → 교착상태 순으로 설정 문제가 하나씩 드러나는 구조였습니다.

**근본적 해결을 위한 제안**

1. 누수 코드 수정: 처리가 끝난 데이터를 주기적으로 해제(`del`/`pop`, 캐시 크기 상한)
2. 운영 보호선: systemd `MemoryMax=` 또는 cgroup `memory.max`로 OS 차원의 상한을 두고, 앱 재시작 정책(`Restart=on-failure`)을 병행
3. 관제 개선: 시스템 `MEM%`가 아닌 **프로세스 RSS(MB)** 기준 경고, 부모/자식 프로세스 트리 합산, 몇 초 단위 샘플링
