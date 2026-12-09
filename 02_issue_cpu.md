# [Bug] CPU 과점유 - CPU_MAX_OCCUPY=100에서 부하 지표가 50%를 넘는 순간 CpuWorker가 프로세스를 종료(SIGTERM)

> **Labels**: `bug`, `cpu`, `watchdog`, `agent-leak-app`
> 측정 환경: **VirtualBox VM `b4-1` · Ubuntu 22.04.5 LTS · kernel 5.15.0-202-generic · x86_64 · RAM 약 2GB(1963.9MiB)** · 일반 계정 `agent-admin` · 바이너리 `agent-leak-app-x86`
> 관제 도구: B4-1 `monitor.sh` 복사본(`tools/monitor_b42.sh`) · 케이스 실행기 `tools/run_case.sh`
> 원본 증거(VM, 2026-12-09 실측): `evidence/runs/cpu_100`, `cpu_50` · 스크린샷 `evidence/screenshots/03_cpu100_top_1.png`, `03_cpu100_top_2.png`
> 보조 증거(샌드박스 Ubuntu 24.04, 비교용): `evidence/runs_sandbox/cpu_100`, `cpu_70`, `cpu_50`, `cpu_30`, `oom_512`, `mem_257`, `dl_512_100_t`

## 1. Description (현상 설명)

`MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100`, `MULTI_THREAD_ENABLE=false`로 실행하면 Boot Sequence는 통과하지만 시작 점검 화면에 `[ CPU ] Limit: 100% [ WARNING: Recommend Under 50% ]`가 표시됩니다. 이후 `CpuWorker`가 부하(`Current Load`)를 약 3초 간격으로 올리다가, **50%를 처음 넘는 샘플(55.29%)에서 `CPU Threshold Violated!`를 기록하고 프로세스가 종료**됩니다. 실행 41초 시점이며 종료 코드는 `143`(=128+15, SIGTERM)입니다. 메모리 장애(SIGKILL, 137)와 종료 신호가 다릅니다.

- **언제/조건**: `MEMORY_LIMIT`이 257 이상(메모리 장애가 가려지는 설정)이고 `CPU_MAX_OCCUPY`가 70 또는 100일 때, 실행 26~41초 사이
- **재현 빈도**: VM 1회 + 샌드박스 5회 = 6회 모두 종료 (아래 표)

### 재현 방법

```bash
export AGENT_HOME=/home/agent-admin/agent-app AGENT_PORT=15034 \
       AGENT_UPLOAD_DIR=/home/agent-admin/agent-app/upload_files \
       AGENT_KEY_PATH=/home/agent-admin/agent-app/api_keys AGENT_LOG_DIR=/var/log/agent-app
export MEMORY_LIMIT=512 CPU_MAX_OCCUPY=100 MULTI_THREAD_ENABLE=false
cd $AGENT_HOME && ./agent-leak-app-x86          # 약 40초 뒤 종료
# 증거 수집까지 한 번에: tools/run_case.sh cpu_100 512 100 false 120 30
```

| 환경 | 실행 | MEMORY_LIMIT / CPU_MAX_OCCUPY / THREAD | 종료 시점(실행 시간) | 종료 시 부하 | exit |
|---|---|---|---|---|---|
| **VM** | `cpu_100` | 512 / 100 / false | **41초** | **55.29%** | 143 |
| 샌드박스 | `cpu_100` | 512 / 100 / false | 32초 | 52.38% | 143 |
| 샌드박스 | `oom_512` | 512 / 100 / false | 40초 | 53.07% | 143 |
| 샌드박스 | `mem_257` | 257 / 100 / false | 35초 | 54.82% | 143 |
| 샌드박스 | `cpu_70` | 512 / 70 / false | 35초 | 54.97% | 143 |
| 샌드박스 | `dl_512_100_t` | 512 / 100 / **true** | 26초 | 53.39% | 143 |

## 2. Evidence & Logs (증거 자료)

### 2-1. 프로그램 실행 로그 (핵심 구간, VM `evidence/runs/cpu_100/app.stdout`)

```
 [ CPU    ] Limit: 100%  		[ WARNING: Recommend Under 50% ]
2026-12-09 15:16:25,598 [INFO] [CpuWorker] Started. Maximum CPU Limit: 100%
2026-12-09 15:16:28,710 [INFO] [CpuWorker] Current Load: 5.93%
2026-12-09 15:16:41,166 [INFO] [CpuWorker] Current Load: 19.26%
2026-12-09 15:16:53,627 [INFO] [CpuWorker] Current Load: 43.21%
2026-12-09 15:16:59,878 [INFO] [CpuWorker] Current Load: 48.48%
2026-12-09 15:17:02,990 [INFO] [CpuWorker] Current Load: 55.29%
2026-12-09 15:17:03,091 [CRITICAL] [CpuWorker] CPU Threshold Violated! (55.290000000000006%).
```

> 참고: 미션 문서 예시의 `WATCHDOG: INITIATING EMERGENCY ABORT (SIGTERM)` 문구는 이 바이너리 출력에 없었습니다. 종료 근거는 위 `CPU Threshold Violated!` 로그와 종료 코드 143(SIGTERM)입니다.

### 2-2. 같은 시각 OS 도구 출력 (`top` 캡처, VM `evidence/runs/cpu_100`)

앱이 `Current Load: 19.26%`를 기록한 시각(15:16:41)과 `44.63%`를 기록한 시각(15:16:56)에 `top`을 캡처했습니다.

![15:16:41 top](evidence/screenshots/03_cpu100_top_1.png)
![15:16:56 top](evidence/screenshots/03_cpu100_top_2.png)

```
    PID USER      PR  NI    VIRT    RES    SHR S  %CPU  %MEM     TIME+ COMMAND
  73215 agent-a+  30  10   26820  18128  10000 S   1.0   0.9   0:00.20 agent-leak-app-
  73194 agent-a+  20   0    2992   1072    952 S   0.0   0.1   0:00.20 agent-leak-app-
```

(위 스크린샷 15:16:41 캡처의 프로세스 행. 15:16:56 캡처에서는 자식 프로세스 `%CPU 0.7`, `TIME+ 0:00.31`.) 같은 구간의 `monitor.sh` 로그입니다.

```
[2026-12-09 15:16:41] PID:73194 CPU:2.2% MEM:19.6% DISK_USED:65% PCPU:3.2% RSS:18.8MB THREADS:2 PROCS:2
[2026-12-09 15:16:57] PID:73194 CPU:3.3% MEM:19.6% DISK_USED:65% PCPU:3.3% RSS:18.8MB THREADS:2 PROCS:2
```

![앱 부하 지표와 OS 프로세스 CPU 비교](evidence/charts/02_cpu_load_vs_os.png)

### 2-3. 관측 사실과 한계 (중요)

| 구분 | 앱 로그 `Current Load` | OS 관점 (`monitor.sh` PCPU, `top`) |
|---|---|---|
| 15:16:41 | 19.26% | 프로세스 `%CPU` 1.0, `PCPU` 3.2% |
| 15:16:56~57 | 44.63% | 프로세스 `%CPU` 0.7, `PCPU` 3.3% |
| `cpu_100` 전체 실행 | 5% → 55.29% | `PCPU` 최대 3.3%, 시스템 `CPU` 최대 7.3% |

**`top`/`ps`/`monitor.sh` 어디에서도 프로세스 CPU 급상승은 관측되지 않았고, 급상승은 앱 로그의 `Current Load` 지표로만 확인됩니다.** 샌드박스에서도 같았고(프로세스 CPU 최대 8%), 본인 VM에서 재현해도 같은 결과였습니다. 미션 문서는 "`top`/`ps`/관제에서 급상승 구간 캡처"를 요구하지만 이 앱의 부하 값은 커널이 집계한 CPU 시간과 다른 앱 자체 지표로 보입니다(구현은 미션 규칙상 확인하지 않은 추론).

`top` 화면 위쪽의 `%Cpu(s)` 줄은 15~16% `us`를 보이지만, 이는 시스템 전체 값이고 앱 프로세스 행은 0.7~1.0%입니다. 이 시스템 값이 무엇에서 나왔는지는 확인하지 못했고, 앱의 CPU 점유가 아니라는 것만 프로세스 행으로 확인했습니다.

## 3. Root Cause Analysis (원인 분석)

**설정 문제와 종료 조건** — 시작 점검에서 `CPU 100%`는 권장 범위(50% 미만)를 벗어난 값으로 경고됩니다. `CpuWorker`는 `CPU_MAX_OCCUPY`를 부하 상한(`Maximum CPU Limit`)으로 삼아 부하를 점진적으로 올립니다. 부하가 **50%를 넘는 첫 샘플**에서 종료가 일어났고(VM 48.48→55.29%, 샌드박스 46.7→52.4% 등), 6회 모두 같은 구간이었으므로 내부 임계값은 50%로 판단합니다.

| CPU_MAX_OCCUPY | 부하 상한 | 결과 |
|---|---|---|
| 100, 70 | 50%보다 높음 → 임계값에 도달 가능 | 26~41초에 종료 |
| 50, 30 | 상한이 50% 이하 → 임계값에 도달하지 않음 | 120초 동안 종료 없음 (50: VM·샌드박스, 30: 샌드박스) |

(51~69 구간은 측정하지 않았습니다.)

**시스템 동작** — 종료 코드가 143(SIGTERM)이라는 점이 메모리 보호 정책(SIGKILL, 137)과 다릅니다. SIGTERM은 프로세스가 정리 작업을 할 수 있는 정상 종료 요청이므로, 과점유 방지 정책이 "시스템을 보호하기 위한 의도된 종료"를 선택했다는 근거입니다. 오류로 인한 크래시가 아닙니다.

**OS 원리** — 한 프로세스가 CPU를 오래 독점하면 스케줄러가 다른 프로세스에 CPU를 줄 수 있는 시간이 줄어 시스템 전체 응답이 느려집니다. 이 앱은 시작 시 `nice=10`으로 우선순위를 낮추는 보호 장치(`SafetyGuard`)를 두고, 그래도 임계를 넘으면 종료하는 2단계 구조입니다. 실제로 `top`의 `NI` 열에서 자식 프로세스가 `10`임을 확인할 수 있습니다.

**관제 관점의 발견 (B4-1 monitor.sh와 연결)** — 4-1 원본의 `CPU:`는 `/proc/stat`으로 계산한 **시스템 전체 CPU**입니다. 앱의 부하 지표가 55%까지 올라가는 동안에도 이 값은 2~7%대였기 때문에 4-1 로그만으로는 임박한 종료를 알 수 없습니다. 미션이 요구하는 "시스템 전체가 아닌 특정 프로세스의 CPU"를 보려면 프로세스별 CPU가 필요해서 `/proc/<pid>/stat`의 utime+stime 차이로 계산하는 `PCPU` 항목을 추가했습니다. 그 `PCPU`도 3%대에 머물렀으므로, **이 앱의 위험 신호는 OS 지표가 아니라 앱 로그에 있습니다.**

## 4. Workaround & Verification (조치 및 검증)

**조치 내용** — `CPU_MAX_OCCUPY`를 100 → 50으로 바꾸고 다른 조건(`MEMORY_LIMIT=512`, `MULTI_THREAD_ENABLE=false`)은 그대로 둔 채 새로 실행했습니다.

| 구분 | 환경 | CPU_MAX_OCCUPY | 결과 | 생존 시간 | 부하 최대값 | 비고 |
|---|---|---|---|---|---|---|
| Before | VM | 100 | `Threshold Violated`, SIGTERM(143) | **41초** | 55.29% | |
| After | VM | 50 | 종료 없음 | **120초 이상** (관측 종료) | 50.00% | `Peak reached` 2회, `Cooldown complete` 1회 |
| Before | 샌드박스 | 70 | `Threshold Violated`, SIGTERM(143) | 35초 | 54.97% | 보조 |
| After | 샌드박스 | 30 | 종료 없음 | 120초 이상 | 30.00% | 보조, `Peak reached` 후 `Cooldown` 반복 |

After 구간 앱 로그 (VM `evidence/runs/cpu_50/app.stdout`):

```
2026-12-09 14:59:53,882 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
2026-12-09 15:00:18,810 [INFO] [CpuWorker] Cooldown complete (5.00%). Resuming load increase...
2026-12-09 15:00:49,962 [INFO] [CpuWorker] Peak reached (50.00%). Starting cooldown...
```

> After 행의 종료 코드 143은 앱이 아니라 측정 스크립트가 120초 시점에 종료시킨 값입니다 (`meta.txt`의 `reason=maxsec(120s)`).

**결과 확인 (Before & After)**

- `CPU_MAX_OCCUPY`를 50 이하로 낮추면 부하가 상한(50%)에서 멈추고 `Cooldown`으로 5%까지 내려갔다가 다시 오르는 **주기적 패턴**이 되어 종료되지 않았습니다 (그래프 오른쪽).
- 생존 시간: VM 기준 **41초 → 120초 이상**(관측 한도까지 종료 없음).
- 이 조건(`MEMORY_LIMIT=512` + `CPU_MAX_OCCUPY` 50 이하)에서는 메모리 이슈에서 본 `MemoryWorker`도 함께 동작하며, 힙이 한도(525MB)에 닿으면 `cleanup`으로 대응합니다 (`cpu_50`에서 15:00:09에 확인).

**근본적 해결을 위한 제안**

1. 부하를 만드는 작업을 상한 이하로 제한(스로틀링)하고, 부하 지표가 임계에 가까워지면 먼저 작업량을 줄이도록 앱을 수정
2. OS 차원의 보호선: systemd `CPUQuota=`, cgroup `cpu.max`로 프로세스 CPU 점유율에 상한 설정
3. 관제 개선: 시스템 전체 CPU 대신 **프로세스별 CPU(PCPU)** 를 기록하고, 앱 자체 부하 지표(로그의 `Current Load`)와 OS 지표를 함께 경고 기준으로 사용
