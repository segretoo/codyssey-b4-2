# B4-2 제출 패키지 - 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

[B4-1 `monitor.sh`](https://github.com/segretoo/codyssey-b4-1)로 제공 앱(`agent-leak-app`)의 **메모리 누수 · CPU 과점유 · 교착상태**를 재현하고 분석한 이슈 리포트 3건입니다. 증거는 본인 VirtualBox VM(Ubuntu 22.04.5)에서 직접 실행해 수집했습니다.

## 결과 요약

| 장애 | 재현 설정 | 증상 | 조치 후 |
|---|---|---|---|
| 메모리 누수(OOM) | `MEMORY_LIMIT=256` | 힙이 25MB씩 증가해 39초에 `MemoryGuard`가 SIGKILL(137) | `MEMORY_LIMIT=512`+`CPU_MAX_OCCUPY=50`: 종료 없음, 525MB에서 `cleanup` 반복 |
| CPU 과점유 | `MEMORY_LIMIT=512`, `CPU_MAX_OCCUPY=100` | 앱 부하 지표가 50%를 넘는 첫 샘플(55.29%)에서 SIGTERM(143), 41초 | `CPU_MAX_OCCUPY=50`: 120초 이상 생존, `Cooldown` 반복 |
| 교착상태 | `MULTI_THREAD_ENABLE=true`(+512/50) | 9초 시점 `BLOCKED` 로그 후 정지, PID 생존, CPU 0%, 스레드 전부 futex 대기 | `MULTI_THREAD_ENABLE=false`: 정상 동작, `BLOCKED` 0건 |

## 구성

| 파일 | 내용 |
|---|---|
| `01_issue_oom.md` | [Bug] Memory Leak(OOM) - MEMORY_LIMIT 128/256 → 31초/39초에 SIGKILL(137), 512+CPU50 → 종료 없음 |
| `02_issue_cpu.md` | [Bug] CPU 과점유 - CPU_MAX_OCCUPY 100/70 → 부하 50% 초과 시 SIGTERM(143), 50/30 → 120초 생존 |
| `03_issue_deadlock.md` | [Bug] Deadlock - MULTI_THREAD_ENABLE=true → 로그 정지·PID 생존·futex 대기, false → 정상 |
| `04_B4-1_B4-2_연관성_점검.md` | 4-1 `monitor.sh`가 4-2에서 어디까지 쓰였고 무엇을 보강했는지 |
| `05_analysis_scheduling.md` | [Analysis] **보너스 과제** - `Scheduler` 로그 패턴으로 스케줄링 알고리즘 추론 (끼어들기 없이 B→C→A 순서, 비선점 Priority로 추론) |
| `tools/monitor_b42.sh` | 4-1 `monitor.sh` + 프로세스 트리 합산 RSS/PCPU/THREADS 추가 (원본은 수정하지 않음) |
| `tools/run_case.sh` | 케이스 1건 실행 + 관제 + 스냅샷 수집기 |
| `evidence/runs/*` | **VM 실측** 실행별 원본 (`app.stdout`, `monitor.log`, `snapshots.txt`, `meta.txt` 등) |
| `evidence/runs_sandbox/*` | 샌드박스(Ubuntu 24.04) 보조 실행 원본. 리포트에서 "샌드박스"로 표시한 값만 여기서 인용 |
| `evidence/charts/*.png` | 리포트에 쓴 그래프 4개 (VM 데이터 기준) |
| `evidence/screenshots/*.png` | VM 터미널 캡처 (환경, 로그, `top`, `ps`) |

## 측정 환경

| 구분 | VM (주 증거) | 샌드박스 (보조 증거) |
|---|---|---|
| OS / 커널 | Ubuntu 22.04.5 LTS / 5.15.0-202-generic | Ubuntu 24.04.5 LTS / 6.18.44 |
| 메모리 | 약 2GB (VirtualBox) | 8GB |
| 실행 계정 | 일반 계정 `agent-admin` | 일반 계정 `agent-admin` |
| 사용 범위 | 3개 리포트의 모든 Before/After 핵심 수치 | 추가 조합(`mem_257`, `cpu_70`, `cpu_30`, `dl_512_100_t`, `dl_256_100_t`, `oom_512`, `oom_128_rerun`)과 비교 |

같은 설정에서 **종료 지점(힙 150MB/275MB, 부하 50% 초과)은 두 환경이 같았고 도달 시간만 달랐습니다** (예: 256MB 한도 33초 → 39초).

## 본인 환경에서 재실행

```bash
cd tools
./run_case.sh oom_256 256 100 false 150 30      # 메모리 (Before)
./run_case.sh oom_after 512 50 false 150 30     # 메모리 (After)
./run_case.sh cpu_100 512 100 false 120 30      # CPU    (Before)
./run_case.sh cpu_50  512 50  false 120 30      # CPU    (After)
./run_case.sh dl_before 512 50 true  160 90     # 교착   (Before)
./run_case.sh dl_after  512 50 false 90  90     # 교착   (After)
```

인자는 `LABEL MEMORY_LIMIT CPU_MAX_OCCUPY MULTI_THREAD_ENABLE [MAXSEC] [STALL_SEC]`입니다. 바이너리는 `$AGENT_HOME/agent-leak-app-x86`(없으면 `APP_BIN`으로 지정)를 쓰고, 결과는 `tools/runs/<label>/`에 쌓입니다. 실행기는 `AGENT_LOG_DIR`을 비우므로, 4-1 cron의 `monitor.sh`가 같은 로그에 쓰고 있다면 측정 전에 cron을 멈춰야 합니다(이번 측정에서는 `crontab`을 백업·해제한 뒤 복원).

## 미션 문서와 달랐던 점

- 미션 예시의 `SELF-TERMINATED`, `WATCHDOG` 문구는 이 바이너리 출력에 없었습니다. 실제 문구는 `Self-terminating process N to prevent system instability.`, `CPU Threshold Violated! (X%)`입니다.
- 앱은 **부모(부트로더)와 자식(실제 작업)** 2개 프로세스입니다. 첫 번째 PID만 보면 RSS가 약 1~2MB로 고정되어 보입니다.
- 설정에 따라 장애가 드러나는 순서가 있습니다: 메모리 → CPU → 교착. 한 장애를 해소하면 다음이 나타납니다.
- **CPU 과점유는 OS 지표로 급상승이 보이지 않았습니다.** 앱 로그 `Current Load`가 5%→55%로 오르는 동안 `top`의 프로세스 `%CPU`는 0.7~1.0%, `monitor.sh`의 `PCPU`는 최대 3.3%였습니다 (`02_issue_cpu.md` 2-3).
- `MULTI_THREAD_ENABLE=false`에서 `Scheduler`의 작업은 등록 순서(A, B, C)와 다르게 B → C → A로, 끼어들기 없이 순차 실행됐습니다. 미션의 보너스 예시(라운드 로빈 패턴)와 달리 끼어들기가 관측되지 않아 `05_analysis_scheduling.md`에서 비선점 Priority로 추론했습니다.

## 한계

- 임계값 추정은 로그 관측 기반입니다: 메모리는 256/257 부근, CPU는 50%(`CPU_MAX_OCCUPY` 51~69 구간은 미측정). 같은 설정을 VM에서 각 1회씩만 실행했습니다.
- VM 측정 일부 샘플에서 `PCPU`가 100%를 넘거나 시스템 `CPU`가 100%로 찍히는 값이 있었습니다. 앞뒤 샘플과 어긋나는 측정 오차로 보고 해석에서 제외했습니다(원인 미확인).
- 앱 소스/내부 구현은 미션 규칙상 확인하지 않았습니다.
- 커널 대기 함수(WCHAN)는 앱 소유 계정이 아니면 `-`로만 보입니다. 이름은 커널별로 다릅니다(5.15 `futex_wait_queue_me`, 6.x `futex_do_wait`).
