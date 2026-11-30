# [Bug] CPU 과점유 - CPU_MAX_OCCUPY=100에서 부하 지표가 50%를 넘는 순간 CpuWorker가 프로세스를 종료(SIGTERM)

> **Labels**: `bug`, `cpu`, `watchdog`, `agent-leak-app`
> 측정 환경: Ubuntu 24.04.5 LTS (x86_64, kernel 6.18.44) · 2 vCPU / 8GB RAM · 일반 계정 `agent-admin` · 바이너리 `agent-leak-app-x86`
> 관제 도구: B4-1 `monitor.sh` 복사본(`tools/monitor_b42.sh`) · 케이스 실행기 `tools/run_case.sh`
> 원본 증거: `evidence/runs/cpu_100`, `cpu_70`, `cpu_50`, `cpu_30`, `oom_512`, `mem_257`, `dl_512_100_t`

## 1. Description (현상 설명)

`MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`로 실행하면 Boot Sequence는 통과하지만 시작 점검 화면에 `[ CPU ] Limit: 100% [ WARNING: Recommend Under 50% ]`가 표시됩니다. 이후 `CpuWorker`가 부하(`Current Load`)를 3초 안팎 간격으로 올리다가, **50%를 처음 넘는 샘플(52.38%)에서 `CPU Threshold Violated!`를 기록하고 프로세스가 종료**됩니다. 실행 31초 시점이며 종료 코드는 `143`(=128+15, SIGTERM)입니다. 메모리 장애(SIGKILL)와 종료 신호가 다릅니다.

- **언제/조건**: `MEMORY_LIMIT`이 257 이상(메모리 장애가 가려지는 설정)이고 `CPU_MAX_OCCUPY`가 70 또는 100일 때, 실행 24~40초 사이
- **재현 빈도**: 5회 모두 종료 (아래 표)

### 재현 방법

```bash
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 \
       AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files \
       AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
cd $AGENT_HOME && ./agent-leak-app-x86          # 약 30초 뒤 종료
# 증거 수집까지 한 번에: tools/run_case.sh cpu_100 512 100 false 120 30
```

| 실행 | MEMORY_LIMIT / CPU_MAX_OCCUPY / THREAD | 종료 시점(로그) | 종료 시 부하 | exit |
|---|---|---|---|---|
| cpu_100 | 512 / 100 / false | 31초 | 52.38% | 143 |
| oom_512 | 512 / 100 / false | 40초 | 53.07% | 143 |
| mem_257 | 257 / 100 / false | 33초 | 54.82% | 143 |
| cpu_70 | 512 / 70 / false | 34초 | 54.97% | 143 |
| dl_512_100_t | 512 / 100 / **true** | 24초 | 53.39% | 143 |

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로그램 실행 로그 (핵심 구간, `evidence/runs/cpu_100/app.stdout`)

```
 [ CPU    ] Limit: 100% [ WARNING: Recommend Under 50% ]
2026-11-13 07:40:37,129 [INFO] [CpuWorker] Started. Maximum CPU Limit: 100%
2026-11-13 07:40:40,246 [INFO] [CpuWorker] Current Load: 13.06%
2026-11-13 07:40:49,585 [INFO] [CpuWorker] Current Load: 25.18%
2026-11-13 07:40:58,932 [INFO] [CpuWorker] Current Load: 45.28%
2026-11-13 07:41:05,165 [INFO] [CpuWorker] Current Load: 52.38%
2026-11-13 07:41:05,266 [CRITICAL] [CpuWorker] CPU Threshold Violated! (52.38%).
```

> 참고: 미션 문서 예시의 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` 문구는 이 바이너리 출력에 없었습니다. 종료 근거는 위 `CPU Threshold Violated!` 로그와 종료 코드 143(SIGTERM)입니다.

### 2-2. monitor.sh 관제 로그와 시스템 도구 (`evidence/runs/cpu_100`)

```
[2026-11-13 07:41:03] PID:29927 CPU:1.5% MEM:6.4% DISK_USED:32% PCPU:0.0% RSS:19.8MB THREADS:2 PROCS:2
```

```
  PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
29950 agent-a+  30  10   23792  18004   9540 S   6.0   0.2   0:00.31 agent-leak-app-
29927 agent-a+  20   0    2940   2232   1976 S   0.0   0.0   0:00.06 agent-leak-app-
```

![앱 부하 지표와 OS 프로세스 CPU 비교](evidence/charts/02_cpu_load_vs_os.png)

### 2-3. 관측 사실과 한계 (중요)

| 구분 | 앱 로그 `Current Load` | OS 관점 (`monitor.sh` PCPU, `top`) |
|---|---|---|
| 종료 직전 값 | 52.38% | 프로세스 CPU 0~6%, 시스템 CPU 3% 이하 |
| 이번 측정의 모든 CPU 시나리오 실행 | - | 프로세스 CPU 최대 8% |

**`top`/`ps`/`monitor.sh` 어디에서도 CPU 급상승은 관측되지 않았고, 급상승은 앱 로그의 `Current Load` 지표로만 확인됩니다.** 미션 문서는 "`top`/`ps`/관제에서 급상승 구간 캡처"를 요구하지만 이 환경에서는 재현되지 않았습니다. 앱이 보고하는 부하 값은 커널이 집계한 CPU 시간과 다른, 앱 자체 지표로 보입니다(구현은 미션 규칙상 확인하지 않은 추론). 본인 VM에서 같은 조건으로 재실행했을 때 `top`에 급상승이 보이면 이 항목의 캡처를 교체해 주세요.

## 3. Root Cause Analysis (원인 분석)

**설정 문제와 종료 조건** — 시작 점검에서 `CPU 100%`는 권장 범위(50% 미만)를 벗어난 값으로 경고됩니다. `CpuWorker`는 `CPU_MAX_OCCUPY`를 부하 상한(`Maximum CPU Limit`)으로 삼아 부하를 점진적으로 올립니다. 부하가 **50%를 넘는 첫 샘플**에서 종료가 일어났고(46.7→52.4%, 47.5→53.1%), 5회 모두 같은 구간이었으므로 내부 임계값은 50%로 판단합니다.

| CPU_MAX_OCCUPY | 부하 상한 | 결과 |
|---|---|---|
| 100, 70 | 50%보다 높음 → 임계값에 도달 가능 | 24~40초에 종료 |
| 50, 30 | 상한이 50% 이하 → 임계값에 도달하지 않음 | 120초 동안 종료 없음 |

(51~69 구간은 측정하지 않았습니다.)

**시스템 동작** — 종료 코드가 143(SIGTERM)이라는 점이 메모리 보호 정책(SIGKILL, 137)과 다릅니다. SIGTERM은 프로세스가 정리 작업을 할 수 있는 정상 종료 요청이므로, 과점유 방지 정책이 "시스템을 보호하기 위한 의도된 종료"를 선택했다는 근거입니다. 오류로 인한 크래시가 아닙니다.

**OS 원리** — 한 프로세스가 CPU를 오래 독점하면 스케줄러가 다른 프로세스에 CPU를 줄 수 있는 시간이 줄어 시스템 전체 응답이 느려집니다. 이 앱은 시작 시 `nice=10`으로 우선순위를 낮추는 보호 장치(`SafetyGuard`)를 두고, 그래도 임계를 넘으면 종료하는 2단계 구조입니다.

**관제 관점의 발견 (B4-1 monitor.sh와 연결)** — 4-1 원본의 `CPU:`는 `/proc/stat`으로 계산한 **시스템 전체 CPU**입니다. 2 vCPU 환경에서는 한 프로세스가 코어 하나를 100% 써도 시스템 값은 50%로 보이고, 이 앱처럼 값이 낮으면 아예 보이지 않습니다. 미션이 요구하는 "시스템 전체가 아닌 특정 프로세스의 CPU"를 보려면 프로세스별 CPU가 필요해서 `/proc/<pid>/stat`의 utime+stime 차이로 계산하는 `PCPU` 항목을 추가했습니다.

## 4. Workaround & Verification (조치 및 검증)

**조치 내용** — `CPU_MAX_OCCUPY`를 100 → 50 / 30으로 바꾸고 다른 조건(`MEMORY_LIMIT=512`, `MULTI_THREAD_ENABLE=false`)은 그대로 둔 채 새로 실행했습니다.

| 구분 | CPU_MAX_OCCUPY | 결과 | 생존 시간 | 부하 최대값 | 비고 |
|---|---|---|---|---|---|
| Before | 100 | `Threshold Violated`, SIGTERM(143) | **31초** | 52.38% | |
| Before | 70 | `Threshold Violated`, SIGTERM(143) | **34초** | 54.97% | |
| After | 50 | 종료 없음 | **120초 이상** (관측 종료) | 50.00% | `Cooldown complete (5.00%)` 2회 |
| After | 30 | 종료 없음 | **120초 이상** (관측 종료) | 30.00% | `Cooldown` 3회 |

After 구간 앱 로그 (`evidence/runs/cpu_50/app.stdout`):

```
2026-11-13 07:26:24,871 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
2026-11-13 07:27:33,414 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
```

> After 행의 종료 코드 143은 앱이 아니라 측정 스크립트가 120초 시점에 종료시킨 값입니다 (`meta.txt`의 `reason=maxsec(120s)`).

**결과 확인 (Before & After)**

- `CPU_MAX_OCCUPY`를 50 이하로 낮추면 부하가 상한(50%)에서 멈추고 `Cooldown`으로 5%까지 내려갔다가 다시 오르는 **주기적 패턴**이 되어 종료되지 않았습니다 (그래프 오른쪽).
- 생존 시간: **31~34초 → 120초 이상**(관측 한도까지 종료 없음).
- 이 조건(`MEMORY_LIMIT=512` + `CPU_MAX_OCCUPY` 50 이하)에서는 메모리 이슈에서 본 `MemoryWorker`도 함께 동작하며, 힙이 한도에 닿으면 `cleanup`으로 대응합니다.

**근본적 해결을 위한 제안**

1. 부하를 만드는 작업을 상한 이하로 제한(스로틀링)하고, 부하 지표가 임계에 가까워지면 먼저 작업량을 줄이도록 앱을 수정
2. OS 차원의 보호선: systemd `CPUQuota=`, cgroup `cpu.max`로 프로세스 CPU 점유율에 상한 설정
3. 관제 개선: 시스템 전체 CPU 대신 **프로세스별 CPU(PCPU)** 를 기록하고, 앱 자체 부하 지표(로그)와 OS 지표를 함께 경고 기준으로 사용
