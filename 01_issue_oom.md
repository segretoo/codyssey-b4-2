# [Bug] Memory Leak(OOM) - MEMORY_LIMIT=256에서 39초 만에 MemoryGuard가 프로세스를 강제 종료

> **Labels**: `bug`, `memory-leak`, `agent-leak-app`
> 측정 환경: **VirtualBox VM `b4-1` · Ubuntu 22.04.5 LTS · kernel 5.15.0-202-generic · x86_64 · RAM 약 2GB(1963.9MiB)** · 일반 계정 `agent-admin` · 바이너리 `agent-leak-app-x86`
> 관제 도구: B4-1 `monitor.sh` 복사본(`tools/monitor_b42.sh`, 프로세스 RSS 등 항목만 추가) · 케이스 실행기 `tools/run_case.sh`
> 원본 증거(VM, 2026-12-09 실측): `evidence/runs/oom_128`, `oom_256`, `oom_after` · 스크린샷 `evidence/screenshots/01_vm_env.png`, `02_oom128_log.png`
> 보조 증거(샌드박스 Ubuntu 24.04, 비교용): `evidence/runs_sandbox/oom_128`, `oom_128_rerun`, `oom_256`

## 1. Description (현상 설명)

`agent-leak-app`을 `MEMORY_LIMIT=256`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`로 실행하면 Boot Sequence는 모두 통과하고 `Agent READY`까지 출력됩니다. 그 뒤 약 3초마다 힙이 25MB씩 늘어나다가 **실행 39초 만에** `MemoryGuard`가 프로세스를 종료합니다. 종료 코드는 `137`(=128+9, SIGKILL)입니다.

- **언제**: 실행 직후부터 선형으로 증가, 힙이 `MEMORY_LIMIT` 이상이 되는 순간 종료 (한도 256MB → 39초, 한도 128MB → 31초)
- **조건**: 시작 시 점검 화면에 `[ WARNING: Recommend Over 256MB ]`가 표시되는 설정(`MEMORY_LIMIT` ≤ 256)
- **재현 빈도**: VM에서 128/256MB 각 1회 모두 종료. 샌드박스에서도 128MB 2회, 256MB 1회 모두 같은 지점(150MB / 275MB)에서 종료

### 재현 방법

```bash
# 일반 계정(agent-admin)으로 실행. 환경 변수는 4-1 setup_server.sh 기준
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 \
       AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files \
       AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=256 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
cd $AGENT_HOME && ./agent-leak-app-x86          # 약 40초 뒤 종료
# 증거 수집까지 한 번에: tools/run_case.sh oom_256 256 100 false 150 30
```

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로그램 실행 로그 (핵심 구간, `evidence/runs/oom_256/app.stdout`)

```
2026-12-09 14:55:48,839 [INFO] [MemoryWorker] Current Heap: 25MB
2026-12-09 14:55:52,043 [INFO] [MemoryWorker] Current Heap: 50MB
2026-12-09 14:56:01,933 [INFO] [MemoryWorker] Current Heap: 125MB
2026-12-09 14:56:12,920 [INFO] [MemoryWorker] Current Heap: 200MB
2026-12-09 14:56:20,634 [INFO] [MemoryWorker] Current Heap: 250MB
2026-12-09 14:56:24,440 [INFO] [MemoryWorker] Current Heap: 275MB
2026-12-09 14:56:24,442 [CRITICAL] [MemoryGuard] Memory limit exceeded (275MB >= 256MB) / (Recommend Over 256MB)
2026-12-09 14:56:24,442 [CRITICAL] [MemoryGuard] Self-terminating process 61807 to prevent system instability.
```

한도 128MB 실행도 같은 형태로 150MB에서 종료됩니다 (`evidence/runs/oom_128/app.stdout`, 스크린샷 `evidence/screenshots/02_oom128_log.png`).

```
2026-12-09 14:53:59,880 [INFO] [MemoryWorker] Current Heap: 150MB
2026-12-09 14:53:59,880 [CRITICAL] [MemoryGuard] Memory limit exceeded (150MB >= 128MB) / (Recommend Over 256MB)
2026-12-09 14:53:59,881 [CRITICAL] [MemoryGuard] Self-terminating process 61040 to prevent system instability.
```

![oom_128 실행 로그 캡처](evidence/screenshots/02_oom128_log.png)

> 참고: 미션 문서 예시의 `SELF-TERMINATED` 문구는 이 바이너리 출력에 없었고, 위 `Self-terminating process …` 로그가 실제 종료 근거입니다.

### 2-2. monitor.sh 관제 로그 (`evidence/runs/oom_256/monitor.log`)

`PCPU`/`RSS`/`THREADS`/`PROCS`는 B4-1 로그 포맷 뒤에 덧붙인 항목입니다. `RSS`는 앱의 부모+자식 프로세스 합산값입니다.

```
[2026-12-09 14:55:48] PID:61782 CPU:3.1% MEM:19.7% DISK_USED:65% PCPU:0.0% RSS:18.7MB THREADS:2 PROCS:2
[2026-12-09 14:55:56] PID:61782 CPU:6.5% MEM:22.0% DISK_USED:65% PCPU:9.8% RSS:93.9MB THREADS:2 PROCS:2
[2026-12-09 14:56:04] PID:61782 CPU:4.2% MEM:24.5% DISK_USED:65% PCPU:0.0% RSS:143.9MB THREADS:2 PROCS:2
[2026-12-09 14:56:11] PID:61782 CPU:2.1% MEM:27.1% DISK_USED:65% PCPU:0.0% RSS:194.0MB THREADS:2 PROCS:2
[2026-12-09 14:56:19] PID:61782 CPU:2.1% MEM:29.6% DISK_USED:65% PCPU:0.0% RSS:244.0MB THREADS:2 PROCS:2
[2026-12-09 14:56:23] PID:61782 CPU:4.3% MEM:31.1% DISK_USED:65% PCPU:7.4% RSS:273.4MB THREADS:2 PROCS:2
[2026-12-09 14:56:24] HEALTH_FAIL: process=DOWN port=DOWN
```

| 항목 | 시작 | 종료 직전 | 해석 |
|---|---|---|---|
| 프로세스 RSS | 18.7MB | 273.4MB | **약 7MB/초로 선형 증가** (254.7MB / 35초), 감소 구간 없음 |
| 시스템 MEM (4-1 기준) | 19.7% | 31.1% | 2GB 중 11.4%p 증가. 단 시작 값부터 이미 10%를 넘음 (아래 3장) |
| 종료 시점 | - | `HEALTH_FAIL: process=DOWN port=DOWN` | 앱 로그의 종료 시각(14:56:24)과 같은 초 |

![RSS 증가와 한도별 종료 시점](evidence/charts/01_oom_rss.png)

### 2-3. 시스템 도구 출력 (`top`, 종료 2초 전, `evidence/runs/oom_256/snapshots.txt`)

```
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  61782 agent-a+  20   0    2992   1040    920 S   0.0   0.1   0:00.39 agent-leak-app-
  61807 agent-a+  30  10  281836 274396  10224 S   0.0  13.6   0:03.60 agent-leak-app-
```

- 앱은 **부모(PID 61782, RES 약 1MB 고정)와 자식(PID 61807)** 으로 구성되고, 메모리를 쓰는 쪽은 자식입니다. 앱 로그의 `Self-terminating process 61807`도 자식 PID입니다.
- 자식은 `NI 10`(우선순위 낮춤)으로 실행됩니다. 앱 로그에도 `[SafetyGuard] Process priority lowered (nice=10).`가 남습니다.
- 프로세스 CPU는 낮습니다. 자식의 누적 CPU 시간 3.6초 / 약 37초 ≈ 10% 수준이며, 병목은 CPU가 아니라 메모리입니다.

## 3. Root Cause Analysis (원인 분석)

**현상 분석** — `MemoryWorker`가 만든 데이터가 해제되지 않고 쌓이는 **메모리 누수 패턴**입니다. 힙 로그(25MB 단위)와 OS가 본 RSS가 같은 속도로 단조 증가하며, 감소 구간이 한 번도 없습니다. (소스 코드와 내부 구현은 미션 규칙상 확인하지 않았고, 관측된 증가 패턴으로 추론한 결론입니다.)

**시스템 동작** — 힙이 `MEMORY_LIMIT`에 도달(275MB ≥ 256MB)하자 앱 내부 `MemoryGuard`가 `Self-terminating`을 기록하고 프로세스를 종료했습니다. 같은 시점 시스템 메모리 사용률은 31.1%로 여유가 있었으므로 **커널 OOM Killer가 아니라 앱 자체 보호 정책에 의한 종료**로 판단합니다. 종료 지점은 한도에 따라 정해져서 128MB 설정은 150MB, 256MB 설정은 275MB에서 끊겼습니다. 이 두 지점은 VM과 샌드박스에서 동일했고, 달라진 것은 도달 속도뿐입니다.

| 환경 | 128MB 한도 종료 | 256MB 한도 종료 | 25MB 증가 간격 |
|---|---|---|---|
| VM (Ubuntu 22.04, 2GB) | 31초 / 150MB | 39초 / 275MB | 약 3~4.5초 |
| 샌드박스 (Ubuntu 24.04, 8GB) | 19초 / 150MB | 33초 / 275MB | 약 3초 |

**OS 원리** — 프로세스의 물리 메모리 점유량(RSS)이 계속 늘면 다른 프로세스가 쓸 수 있는 가용 메모리가 줄고, 가용 메모리가 바닥나면 스왑 또는 커널 OOM Killer가 개입해 서비스 전체가 영향을 받습니다. 이 앱은 그 전에 스스로 종료하도록 상한(`MEMORY_LIMIT`)을 둔 구조입니다.

**관제 관점의 발견 (B4-1 monitor.sh와 연결)** — 4-1 원본 `monitor.sh`만으로는 이 장애의 원인을 보기 어려웠습니다.

| 4-1 원본 동작 | 4-2에서의 문제 | 조치 |
|---|---|---|
| `MEM`은 시스템 전체 기준, 경고선 10% | 이 VM은 앱이 막 시작한 시점에도 `MEM:19.6%`라서 **경고가 항상 켜져 있어** 누수 여부를 구분하지 못함 | 프로세스 RSS(MB)를 로그에 추가 |
| 첫 번째 매칭 PID만 사용 | 부모 프로세스(RSS 약 1MB)만 측정되면 증가가 보이지 않음 | 자손 프로세스를 합산 |
| cron 1분 주기 | 종료까지 31~39초라 cron으로는 샘플이 0~1개 | 약 2초 간격 루프로 측정 |

> 측정 참고: 이 VM의 일부 샘플에서 `PCPU`가 100%를 넘거나(`oom_128`의 214.9% 등) 시스템 `CPU`가 100.0%로 찍힌 값이 있습니다. 바로 앞뒤 샘플이 0%대인 것으로 보아 샘플링 시점이 어긋난 측정 오차로 판단하고, 해석에는 쓰지 않았습니다(원인은 확인하지 않았습니다). 프로세스가 종료된 직후의 `RSS:0.0MB` 샘플도 제외했습니다.

## 4. Workaround & Verification (조치 및 검증)

**조치 내용** — 환경 변수 `MEMORY_LIMIT`을 조정하며 각각 새로 실행해 비교했습니다. (`tools/run_case.sh`)

| 실행 | MEMORY_LIMIT | CPU_MAX_OCCUPY | 결과 | 종료 시점(실행 시간) | 종료 시 힙 |
|---|---|---|---|---|---|
| Before 1 | 128 | 100 | `MemoryGuard` 종료 (exit 137) | **31초** | 150MB ≥ 128MB |
| Before 2 | 256 | 100 | `MemoryGuard` 종료 (exit 137) | **39초** | 275MB ≥ 256MB |
| After | 512 | 50 | **종료 없음** (150초 관측) | - | 525MB에서 `cleanup` 후 50MB로 감소, 반복 |

After 구간의 앱 로그 (`evidence/runs/oom_after/app.stdout`):

```
2026-12-09 14:57:41,160 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-12-09 14:57:49,392 [INFO] [MemoryWorker] Current Heap: 50MB
2026-12-09 14:58:49,299 [WARNING] [MemoryWorker] Memory Usage Reached Limit (525MB). Starting cleanup...
2026-12-09 14:58:57,491 [INFO] [MemoryWorker] Current Heap: 50MB
```

같은 구간의 관제 로그에서도 RSS가 한도 근처에서 떨어졌다가 다시 오르는 톱니 모양이 확인됩니다.

```
[2026-12-09 14:57:39] PID:62864 CPU:3.1% MEM:43.7% DISK_USED:65% PCPU:0.0% RSS:518.5MB THREADS:4 PROCS:2
[2026-12-09 14:57:41] PID:62864 CPU:37.3% MEM:20.3% DISK_USED:65% PCPU:82.1% RSS:18.6MB THREADS:4 PROCS:2
```

**결과 확인 (Before & After)**

- 한도 상향만으로 생존 시간이 늘어납니다: 128MB → 256MB에서 **31초 → 39초(+8초)**. 증가 속도(약 5~7MB/초)는 그대로여서 누수 자체가 고쳐진 것은 아닙니다. (샌드박스에서는 19초 → 33초)
- `MEMORY_LIMIT`을 512로 올리고 CPU 설정까지 권장 범위(50 이하)로 맞추면 한도(525MB)에 닿았을 때 종료되지 않고 `cleanup`이 동작해 약 68초 주기(14:57:41 → 14:58:49)로 반복됩니다 (그래프 오른쪽). After의 종료 코드 143은 앱이 아니라 측정 스크립트가 150초 시점에 끝낸 값입니다 (`meta.txt`의 `reason=maxsec(150s)`).
- 주의: `MEMORY_LIMIT`을 257 이상으로만 올리고 `CPU_MAX_OCCUPY`를 100으로 두면 메모리 장애 대신 **CPU 장애**가 먼저 드러납니다 (→ CPU 과점유 이슈 참고). 이 앱은 메모리 → CPU → 교착상태 순으로 설정 문제가 하나씩 드러나는 구조였습니다.

**근본적 해결을 위한 제안**

1. 누수 코드 수정: 처리가 끝난 데이터를 주기적으로 해제(`del`/`pop`, 캐시 크기 상한)
2. 운영 보호선: systemd `MemoryMax=` 또는 cgroup `memory.max`로 OS 차원의 상한을 두고, 앱 재시작 정책(`Restart=on-failure`)을 병행
3. 관제 개선: 시스템 `MEM%`가 아닌 **프로세스 RSS(MB)** 기준 경고, 부모/자식 프로세스 트리 합산, 몇 초 단위 샘플링
