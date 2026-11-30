# B4-2 제출 패키지 - 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

B4-1 `monitor.sh`로 제공 앱(`agent-leak-app`)의 **메모리 누수 · CPU 과점유 · 교착상태**를 재현하고 분석한 이슈 리포트 3건입니다.

## 구성

| 파일 | 내용 |
|---|---|
| `01_issue_oom.md` | [Bug] Memory Leak(OOM) - MEMORY_LIMIT 128/256 → 18초/33초에 SIGKILL(137), 512+CPU50 → 종료 없음 |
| `02_issue_cpu.md` | [Bug] CPU 과점유 - CPU_MAX_OCCUPY 100/70 → 부하 50% 초과 시 SIGTERM(143), 50/30 → 120초 생존 |
| `03_issue_deadlock.md` | [Bug] Deadlock - MULTI_THREAD_ENABLE=true → 로그 정지·PID 생존·futex 대기, false → 정상 |
| `04_B4-1_B4-2_연관성_점검.md` | 4-1 `monitor.sh`가 4-2에서 어디까지 쓰였고 무엇을 보강했는지 |
| `tools/monitor_b42.sh` | 4-1 `monitor.sh` + 프로세스 트리 합산 RSS/PCPU/THREADS 추가 (원본은 수정하지 않음) |
| `tools/run_case.sh` | 케이스 1건 실행 + 관제 + 스냅샷 수집기 |
| `evidence/runs/*` | 실행별 원본 (`app.stdout`, `monitor.log`, `snapshots.txt`, `meta.txt` 등) |
| `evidence/charts/*.png` | 리포트에 쓴 그래프 3개 |

## 측정 환경 (중요)

- 이 증거는 **Ubuntu 24.04.5 / x86_64 / 2 vCPU / 8GB 샌드박스**에서 일반 계정(`agent-admin`)으로 수집했습니다. 본인 VirtualBox(Ubuntu 22.04)가 아닙니다.
- 제출 전에 **본인 VM에서 아래 3~4건을 다시 돌려 증거를 교체**하길 권장합니다. 특히 CPU는 이 환경에서 OS 지표(`top`)상 급상승이 관측되지 않아(최대 8%), 미션이 요구하는 "top 급상승 캡처"가 비어 있습니다.

## 본인 VM에서 재실행

```bash
cd B4-2_deliverables/tools
./run_case.sh oom_256 256 100 false 150 30      # 메모리 (Before)
./run_case.sh oom_512 512 50  false 150 30      # 메모리 (After)
./run_case.sh cpu_100 512 100 false 120 30      # CPU    (Before)
./run_case.sh cpu_50  512 50  false 120 30      # CPU    (After)
./run_case.sh dl_before 512 50 true  160 90     # 교착   (Before)
./run_case.sh dl_after  512 50 false 90  90     # 교착   (After)
```

인자는 `LABEL MEMORY_LIMIT CPU_MAX_OCCUPY MULTI_THREAD_ENABLE [MAXSEC] [STALL_SEC]`입니다. 아키텍처(`x86_64`/`aarch64`)에 따라 바이너리를 자동 선택하고, 결과는 `runs/<label>/`에 쌓입니다.

## 미션 문서와 달랐던 점

- 미션 예시의 `SELF-TERMINATED`, `WATCHDOG` 문구는 이 바이너리 출력에 없었습니다. 실제 문구는 `Self-terminating process N to prevent system instability.`, `CPU Threshold Violated! (X%)`입니다.
- 앱은 **부모(부트로더)와 자식(실제 작업)** 2개 프로세스입니다. 첫 번째 PID만 보면 RSS가 2.2MB로 고정되어 보입니다.
- 설정에 따라 장애가 드러나는 순서가 있습니다: 메모리 → CPU → 교착. 한 장애를 해소하면 다음이 나타납니다.
- (관측) `MULTI_THREAD_ENABLE=false`에서 `Scheduler`의 Thread-B → C → A 작업은 순차로 실행됐습니다(`dl_after/app.stdout`).

## 한계

- 임계값 추정은 로그 관측 기반입니다: 메모리는 256/257 부근, CPU는 50%(`CPU_MAX_OCCUPY` 51~69 구간은 미측정).
- 앱 소스/내부 구현은 미션 규칙상 확인하지 않았습니다.
