<div align="center">

# 🔍 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

### 메모리 누수 · CPU 과점유 · 교착상태를 관제 데이터로 재현하고, 이슈 리포트 3건 + 스케줄링 추론 1건으로 정리

![Ubuntu](https://img.shields.io/badge/Ubuntu-22.04.5_VM_실측-E95420)
![Reports](https://img.shields.io/badge/이슈_리포트-3건_+_보너스_1건-2a78d6)
![Base](https://img.shields.io/badge/관제-B4--1_monitor.sh_확장-3fb950)

</div>

> "프로그램이 꺼졌다"로 끝내지 않고, 관제 수치와 로그만으로 **왜 멈췄는지 추론하고 같은 조건에서 다시 재현되는 증거로 남기는 것**이 목표입니다.

**미션**: B4-2 · 컴퓨터가 갑자기 느려지거나 멈췄을 때 원인 찾아 고치기

## 프로젝트 개요

제공 앱(`agent-leak-app`)을 설정만 바꿔 실행하면 **메모리 누수(OOM) → CPU 과점유 → 교착상태** 순서로 장애가 하나씩 드러납니다. B4-1에서 만든 [`monitor.sh`](https://github.com/segretoo/codyssey-b4-1)를 확장해 장애마다 재현 → 증거 수집 → 원인 추론 → 환경변수 조정 → Before & After 비교까지 GitHub Issue 형태의 리포트로 정리했습니다.

증거는 본인 VirtualBox VM(Ubuntu 22.04.5, RAM 약 2GB)에서 직접 실행해 모았고, 같은 조합을 한 번 더 돌린 샌드박스(Ubuntu 24.04) 결과는 비교용으로만 표시해 두었습니다. 접근 방향은 두 가지입니다. 첫째, **관측하지 않은 것은 쓰지 않습니다**(예: OS 지표에서 CPU 급상승이 안 보이면 안 보인다고 적음). 둘째, **4-1 `monitor.sh`가 못 본 것**(자식 프로세스, 프로세스별 CPU, 교착 중에도 `[OK]`인 헬스체크)을 장애마다 짚어 관제 개선안으로 연결했습니다.

![RSS 증가와 한도별 종료 시점](evidence/charts/01_oom_rss.png)

## 주요 기능

| 장애 | 증상 (재현 설정) | 조치 후 | 리포트 |
|---|---|---|---|
| 메모리 누수 (OOM) | 한도 256MB에서 힙이 25MB씩 늘어 **39초**에 SIGKILL(137) | 한도 512MB + CPU 50: 종료 없음, 525MB에서 정리(cleanup) 반복 | [Issue #1](https://github.com/segretoo/codyssey-b4-2/issues/1) |
| CPU 과점유 | CPU 100 설정에서 앱 부하가 50%를 넘는 첫 샘플(55.29%)에 SIGTERM(143), **41초** | CPU 50: 120초 이상 생존, 쿨다운 반복 | [Issue #2](https://github.com/segretoo/codyssey-b4-2/issues/2) |
| 교착상태 | 멀티스레드 ON(+512/50)에서 9초 시점 `BLOCKED` 후 정지, PID 생존, CPU 0%, 스레드 전부 futex 대기 | 멀티스레드 OFF: 정상 동작, `BLOCKED` 0건 | [Issue #3](https://github.com/segretoo/codyssey-b4-2/issues/3) |
| 보너스: 스케줄링 | 등록 순서 A,B,C와 달리 B→C→A로, 끼어들기 없이 순차 실행 | 비선점 Priority로 추론 | [Issue #4](https://github.com/segretoo/codyssey-b4-2/issues/4) |

리포트 원문은 각각 [`01_issue_oom.md`](01_issue_oom.md), [`02_issue_cpu.md`](02_issue_cpu.md), [`03_issue_deadlock.md`](03_issue_deadlock.md), [`05_analysis_scheduling.md`](05_analysis_scheduling.md)이고, 4-1 `monitor.sh`를 어디까지 쓰고 무엇을 보강했는지는 [`04_B4-1_B4-2_연관성_점검.md`](04_B4-1_B4-2_연관성_점검.md)에 정리했습니다.

![앱 부하 지표와 OS 프로세스 CPU 비교](evidence/charts/02_cpu_load_vs_os.png)

## 개발 환경

- 언어/런타임: Bash(관제·실행 스크립트), Python 3(그래프 생성 시에만 matplotlib 사용)
- 주요 도구: `ps`, `top -H`, `ps -L`, `/proc/<pid>/stat`, 4-1 `monitor.sh`
- 외부 라이브러리: 관제·분석 스크립트는 리눅스 표준 명령어만 사용. 그래프만 matplotlib
- 실행 방식: 로컬 VM에서 일반 계정(`agent-admin`)으로 실행 (root 불가)
- 측정 환경:

| 구분 | VM (주 증거) | 샌드박스 (보조 증거) |
|---|---|---|
| OS / 커널 | Ubuntu 22.04.5 LTS / 5.15.0-202-generic | Ubuntu 24.04.5 LTS / 6.18.44 |
| 메모리 | 약 2GB (VirtualBox) | 8GB |
| 사용 범위 | 3개 리포트의 Before/After 핵심 수치 | 추가 조합 및 비교용 |

샌드박스에서만 추가로 돌린 조합은 `mem_257`, `cpu_70`, `cpu_30`, `dl_512_100_t`, `dl_256_100_t`, `oom_512`, `oom_128_rerun`입니다. 같은 설정에서 **종료 지점(힙 150MB/275MB, 부하 50% 초과)은 두 환경이 같았고 도달 시간만 달랐습니다**(예: 256MB 한도 33초 → 39초).

## 배포 & 실행 방법

- GitHub 저장소: https://github.com/segretoo/codyssey-b4-2

```bash
cd tools
./run_case.sh oom_256 256 100 false 150 30      # 메모리 (Before)
./run_case.sh oom_after 512 50 false 150 30     # 메모리 (After)
./run_case.sh cpu_100 512 100 false 120 30      # CPU    (Before)
./run_case.sh cpu_50  512 50  false 120 30      # CPU    (After)
./run_case.sh dl_before 512 50 true  160 90     # 교착   (Before)
./run_case.sh dl_after  512 50 false 90  90     # 교착   (After)
```

인자는 `LABEL MEMORY_LIMIT CPU_MAX_OCCUPY MULTI_THREAD_ENABLE [MAXSEC] [STALL_SEC]`입니다. 바이너리는 `$AGENT_HOME/agent-leak-app-x86`(없으면 `APP_BIN`으로 지정)를 쓰고, 결과는 `tools/runs/<label>/`에 쌓입니다. 실행기는 `AGENT_LOG_DIR`을 비우므로 4-1 cron의 `monitor.sh`가 같은 로그에 쓰고 있다면 측정 전에 cron을 멈춰야 합니다.

앱은 실행 조건(일반 계정, 환경변수, `secret.key`, 포트, 로그 권한, 설정 범위)을 부트 시퀀스에서 점검합니다. 이번 실행의 점검 화면입니다 (`evidence/runs/oom_256/app.stdout`).

```
[1/6] Checking User Account               [OK]
   ... Running as service user 'agent-admin' (uid=1001)
[2/6] Verifying Environment Variables     [OK]
   ... All required Envs correct
[3/6] Checking Required Files             [OK]
   ... Verified 'secret.key' with correct key string.
[4/6] Checking Port Availability          [OK]
   ... Port 15034 is available.
[5/6] Verifying Log Permission            [OK]
   ... Log directory is writable: /var/log/agent-app
[6/6] Verifying Mission Environment       [OK]
   ... MEMORY_LIMIT=256MB, CPU_MAX_OCCUPY=100%, MULTI_THREAD_ENABLE=False
```

![교착 중 4-1 헬스체크는 정상이지만 스레드는 모두 futex 대기](evidence/charts/03_deadlock.png)

## 프로젝트 구조

```
codyssey-b4-2/
├── 01_issue_oom.md            # 이슈 리포트: Memory Leak(OOM)
├── 02_issue_cpu.md            # 이슈 리포트: CPU 과점유
├── 03_issue_deadlock.md       # 이슈 리포트: Deadlock
├── 04_B4-1_B4-2_연관성_점검.md  # 4-1 monitor.sh 연결·보강 정리
├── 05_analysis_scheduling.md  # 보너스: 스케줄링 추론
├── tools/
│   ├── monitor_b42.sh         # 4-1 monitor.sh + 프로세스 트리 RSS/PCPU/THREADS
│   ├── run_case.sh            # 케이스 1건 실행 + 관제 + 스냅샷 수집
│   └── env.sh                 # 4-1 기준 환경변수
└── evidence/
    ├── runs/                  # VM 실측 원본 (주 증거)
    ├── runs_sandbox/          # 샌드박스 보조 실행 원본
    ├── charts/                # 리포트용 그래프 4개
    └── screenshots/           # VM 터미널 캡처
```

- `evidence/README.md`: 증거 폴더의 파일·실행 이름·캡처가 각각 무엇인지 정리했습니다.
- `monitor_b42.sh`: 4-1 `monitor.sh`를 수정하지 않고 복사해 항목만 덧붙인 파일입니다. 4-1 원본은 그대로 둡니다.
- `evidence/runs/<label>/`: `app.stdout`(앱 출력), `monitor.log`(관제), `snapshots.txt`(`top`/`ps -L` 반복 캡처), `meta.txt`(시작·종료·종료코드)가 한 세트입니다.
- `evidence/runs_sandbox/`: 리포트에서 "샌드박스"라고 표시한 값만 여기서 인용합니다.

## 증거 찾아보기

장애별로 먼저 볼 곳과 원본 증거 위치입니다. 증거 파일이 각각 무엇인지는 [`evidence/README.md`](evidence/README.md)에 정리했습니다.

| 장애 | 먼저 볼 곳 | 원본 증거 |
|---|---|---|
| 메모리 누수 | [Issue #1](https://github.com/segretoo/codyssey-b4-2/issues/1) 2장 | `evidence/runs/oom_256` (RSS 추이, 종료 로그) |
| CPU 과점유 | [Issue #2](https://github.com/segretoo/codyssey-b4-2/issues/2) 2-3 | `evidence/runs/cpu_100`, 캡처 `screenshots/03_*` |
| 교착상태 | [Issue #3](https://github.com/segretoo/codyssey-b4-2/issues/3) 2장 | `evidence/runs/dl_before`, 스택 `runs_sandbox/dl_stack` |
| 스케줄링 | [Issue #4](https://github.com/segretoo/codyssey-b4-2/issues/4) | `evidence/runs/dl_after/app.stdout` |

## 학습 목표 & 설명

**Q. 메모리 누수는 시스템 전체에 어떤 영향을 주나요?**
**프로세스의 물리 메모리(RSS)가 계속 늘면 다른 프로세스가 쓸 가용 메모리가 줄고, 바닥나면 스왑·커널 OOM Killer가 개입해 서비스 전체가 영향을 받습니다.**

- 이 앱은 그 전에 `MEMORY_LIMIT`에서 `MemoryGuard`가 스스로 종료하는 구조입니다 (힙 150MB/275MB에서 SIGKILL, 종료 코드 137).
- 256MB 한도 종료 시점의 시스템 메모리 사용률은 31.1%였으므로 **커널 OOM Killer가 아니라 앱 자체 보호 정책에 의한 종료**로 판단했습니다.
- RSS가 약 7MB/초로 감소 구간 없이 증가해 누수 패턴으로 판단했고, 증거는 [`01_issue_oom.md`](01_issue_oom.md)에 있습니다.

**Q. 특정 프로세스의 CPU 과점유가 시스템 지연을 일으키는 원리는? 그리고 이번에 실제로 관측됐나요?**
**한 프로세스가 CPU를 오래 독점하면 스케줄러가 다른 프로세스에 줄 시간이 줄어 시스템 전체 응답이 느려집니다. 다만 이 앱에서는 OS 지표의 급상승이 관측되지 않았습니다.**

- 앱 로그의 `Current Load`는 5% → 55.29%로 올랐지만, 같은 시각 `top`의 프로세스 `%CPU`는 0.7~1.0%, `PCPU`는 최대 3.3%였습니다.
- 앱은 시작 시 `nice=10`으로 우선순위를 낮추고(`SafetyGuard`), 부하가 50%를 넘는 첫 샘플에서 SIGTERM(143)으로 종료하는 2단계 보호 구조입니다.
- 종료 코드가 SIGKILL(137)이 아닌 SIGTERM(143)인 점이 "오류 크래시가 아닌 의도된 보호 종료"라는 근거입니다.

**Q. 멈춘 프로세스가 교착상태임을 어떻게 시스템 도구로 증명했나요?**
**PID는 살아 있는데(`ps -ef`) CPU 시간과 RSS가 변하지 않고, 모든 스레드의 대기 지점이 futex로 같으며, 마지막 로그가 서로 반대 자원을 기다리는 `BLOCKED`이기 때문입니다.**

- 교착 이후 44개 샘플 전부 `PCPU 0.0%`, `RSS 18.5MB`이고, `top -H`의 `TIME+`도 그대로입니다.
- 스레드 3개가 모두 `futex_wait_queue_me`에서 잠들어 있어 CPU를 쓰며 도는 스핀(라이브락)이 아니라 **블로킹 대기**입니다.
- 4대 조건 대응: 상호 배제(락 2개), 점유 대기(A 보유 + B 대기, B 보유 + A 대기), 비선점(90초 이상 회수 없음), 순환 대기(T1 → B → T2 → A → T1).

**Q. 4-1 `monitor.sh`를 왜 확장했나요?**
**4-1 원본은 PID/포트와 시스템 전체 수치 중심이라, 이번 장애 3가지의 원인을 가리키지 못했기 때문입니다.**

- 부모+자식 구조라 첫 PID만 보면 RSS가 약 1MB로 보입니다 → 자손 프로세스 합산.
- 이 VM은 앱 시작 직후에도 시스템 `MEM:19.6%`라 10% 경고가 항상 켜져 누수를 구분하지 못합니다 → 프로세스 RSS(MB) 추가.
- 교착 중에도 44회 모두 `[OK]`였습니다 → 앱 로그 무갱신 시간과 `ps -L` 대기 상태 확인 제안.

**Q. 어떤 명령어를 어떤 순서로 썼고, 각 옵션은 무슨 뜻인가요?**
**"죽었나 → 일하나 → 어디서 멈췄나 → 왜 멈췄나" 순서로, 도구마다 보는 것이 다릅니다.**

| 명령 | 의미 | 쓴 곳 |
|---|---|---|
| `ps -ef \| grep agent-leak-app` | `-e` 모든 프로세스, `-f` 자세히(PID·부모 PID·명령어). `grep`으로 앱만 걸러 생존 확인 | 교착 1단계 |
| `top -H` | 실시간 사용량을 **스레드별**로 표시 | 교착: `TIME+` 불변 확인 |
| `ps -L` | **스레드 단위** 목록. `WCHAN`은 대기 중인 커널 함수 | 교착: 전부 futex 대기 |
| `ps -eo pid=,ppid=` | `-o` 출력할 열 지정, `ppid`는 부모 PID, `=`는 헤더 숨김 | 자손 프로세스 찾기 |
| `/proc/meminfo` | 시스템 전체 메모리 정보 | 시스템 `MEM%` |
| `/proc/<pid>/status` | 특정 PID의 실제 올린 메모리(`VmRSS`)와 스레드 수 | 프로세스 RSS 합산 |
| `/proc/<pid>/stat` | 특정 PID의 누적 CPU 시간 | 프로세스 CPU(`PCPU`) |

- `/proc`는 명령어가 아니라 **커널이 현재 상태를 파일처럼 보여 주는 가상 폴더**입니다. `cat /proc/meminfo`처럼 읽습니다.
- `ps`의 `%CPU`는 프로세스 시작 후 평균이라 순간 변화를 못 봐서, `/proc/<pid>/stat`의 증가분으로 `PCPU`를 따로 계산했습니다.

**Q. 보너스: 로그만으로 스케줄링 알고리즘을 어떻게 추론했나요?**
**끼어들기가 없고, 실행 순서가 등록 순서와 다르며, 6회 모두 같다는 세 가지로 비선점 Priority(B > C > A)로 추론했습니다.**

- 한 작업이 20% → 100%를 끝낼 때까지 다른 스레드 로그가 끼어들지 않아 라운드 로빈이 아닙니다.
- 등록은 A, B, C인데 실행은 B → C → A라서 등록 순서 기준 FCFS와 맞지 않습니다.
- 로그에 우선순위 값이 없어 확정은 아닙니다. 한계와 장단점은 [`05_analysis_scheduling.md`](05_analysis_scheduling.md)에 정리했습니다.

![스케줄링 타임라인](evidence/charts/04_scheduling.png)

## 관제 명령어 정리

외워 두지 않아도 되도록 이번에 쓴 명령(★)과 같이 알아 두면 좋은 명령을 모았습니다.

**프로세스 확인**

| 명령 | 의미 |
|---|---|
| ★ `ps -ef \| grep 이름` | 모든 프로세스를 자세히 보고 이름으로 거름 (생존 확인) |
| ★ `ps -eo pid=,ppid=` | 출력 열을 직접 지정. `ppid`는 부모 PID, `=`는 머리글 숨김 |
| ★ `pgrep -x 이름` | 이름이 정확히 같은 프로세스의 PID만 출력 |
| `pstree -p` | 부모-자식 관계를 트리로 표시 |

**실시간 사용량과 스레드**

| 명령 | 의미 |
|---|---|
| ★ `top -H -p PID` | 대상 PID를 스레드별로 실시간 표시 |
| ★ `top -b -n2 -d 0.5` | 배치 모드(파일 저장용), 2회 측정, 두 번째만 사용 |
| ★ `ps -L -o pid,lwp,stat,wchan:22,comm -p PID` | 스레드 단위 목록. `wchan`은 대기 중인 커널 함수 |
| `htop` | `top`의 대화형 버전 |

**`/proc` (커널 상태를 보여 주는 가상 폴더)**

| 경로 | 의미 |
|---|---|
| ★ `/proc/meminfo` | 시스템 전체 메모리 |
| ★ `/proc/stat` | 시스템 전체 CPU 누적 틱 |
| ★ `/proc/PID/status` | 해당 프로세스의 `VmRSS`(실제 올린 메모리), `Threads` |
| ★ `/proc/PID/stat` | 해당 프로세스의 누적 CPU 시간(utime, stime) |
| `/proc/TID/stack` | 스레드의 커널 스택 (root 필요) |

**스택 트레이스 (멈춘 스레드가 어디서 기다리는지)**

| 명령 | 의미 |
|---|---|
| `gdb -p PID -batch -ex "thread apply all bt"` | 모든 스레드의 호출 스택 출력 (교착 확인에 사용) |
| `gstack PID` / `pstack PID` | 위와 같은 일을 하는 간편 명령 (패키지 설치 필요) |
| `sudo cat /proc/TID/stack` | 스레드가 커널 어디서 대기 중인지 |

**신호와 종료 코드**

| 명령 | 의미 |
|---|---|
| ★ `kill -0 PID` | 신호는 보내지 않고 **살아 있는지만** 확인 |
| ★ `kill -TERM PID` | 정중한 종료 요청(15), 종료 코드 143 |
| ★ `kill -KILL PID` | 즉시 강제 종료(9), 종료 코드 137 |
| `echo $?` | 직전 명령의 종료 코드. 128 + 신호 번호 |

**기타**

| 명령 | 의미 |
|---|---|
| ★ `ss -ltn` | LISTEN 중인 TCP 포트 확인 (헬스체크) |
| ★ `df -P /` | 디스크 사용률 |
| ★ `nproc` | CPU 코어 수 (프로세스 CPU 계산에 사용) |
| `tail -f 로그` | 로그를 실시간으로 따라 읽기 |
| `grep -E "패턴1\|패턴2" 로그` | 로그에서 핵심 줄만 추출 |

## 배운 것 & 마무리

> 이 프로젝트를 통해 답할 수 있게 된 질문: **"서버가 갑자기 멈췄을 때, 재부팅하기 전에 어떤 증거를 어떤 순서로 모아야 원인을 말할 수 있는가?"**

**프로세스/메모리** — RSS, 힙, 부모·자식 프로세스, SIGKILL(137)과 SIGTERM(143) / **CPU** — 시스템 CPU와 프로세스 CPU의 차이, `nice`, 앱 지표와 OS 지표의 불일치 / **동시성** — 교착상태 4대 조건, futex 대기, 블로킹 대기와 스핀의 차이 / **스케줄링** — 라운드 로빈·FCFS·Priority와 로그 기반 추론 / **관제** — `/proc/<pid>/stat`, `top -H`, `ps -L`, 샘플링 주기와 헬스체크의 한계

## 참고 / 트러블슈팅

- **미션 문서와 달랐던 점**: 예시의 `SELF-TERMINATED`, `WATCHDOG` 문구는 이 바이너리 출력(VM·샌드박스, `app.stdout`과 `agent_app.log`)에서 한 건도 나오지 않았습니다. 실제 문구는 `Self-terminating process N to prevent system instability.`, `CPU Threshold Violated! (X%)`입니다.
- **설정 의존적 장애 순서**: 한 장애를 해소하면 다음이 나타납니다(메모리 → CPU → 교착). 그래서 After 조건이 다음 장애의 Before와 이어집니다.
- **측정 이상치**: 일부 샘플에서 `PCPU`가 100%를 넘거나 시스템 `CPU`가 100%로 찍혔습니다. 앞뒤 샘플과 어긋나는 측정 오차로 보고 해석에서 제외했습니다(원인 미확인).
- **WCHAN 가시성**: 앱 소유 계정(`agent-admin`)이 아니면 `ps -L`의 WCHAN이 `-`로만 보입니다. 함수 이름도 커널별로 다릅니다(5.15 `futex_wait_queue_me`, 6.x `futex_do_wait`).
- **측정 한계**: 같은 설정을 VM에서 각 1회씩만 실행했고, `CPU_MAX_OCCUPY` 51~69 구간은 측정하지 않았습니다. 앱 소스/내부 구현은 미션 규칙상 확인하지 않았습니다.
- **cron 충돌**: 4-1 cron의 `monitor.sh`와 `run_case.sh`는 같은 로그 디렉터리를 쓰므로, 측정 중에는 cron을 멈췄다가 복원했습니다.
