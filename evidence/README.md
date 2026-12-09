# evidence — 증거 폴더 안내

리포트(이슈 #1~#4)에 인용한 로그와 캡처의 **원본**입니다. 리포트의 숫자와 로그 발췌는 모두 여기서 가져왔습니다.

## 폴더 한눈에 보기

| 폴더 | 내용 | 비고 |
|---|---|---|
| `runs/` | **VM 실측 원본** (Ubuntu 22.04.5, 2026-12-09). 리포트의 Before/After 핵심 수치 출처 | 주 증거 |
| `runs_sandbox/` | 샌드박스(Ubuntu 24.04) 보조 실행. 추가 조합, 스택 트레이스, 비교용 | 리포트에서 "샌드박스"로 표시한 값만 인용 |
| `charts/` | 리포트에 넣은 그래프 4개 | VM 데이터로 생성 |
| `screenshots/` | VM 터미널 캡처 6장 | 환경, 로그, `top`, `ps` |

## `runs/<이름>/` 안의 파일 (실행 1건 = 파일 6개)

| 파일 | 무엇인가 |
|---|---|
| `app.stdout` | 앱이 **터미널에 출력한 전부** (부팅 점검 화면 + 로그) |
| `agent_app.log` | 앱이 로그 디렉터리에 파일로 남긴 로그 (타임스탬프 로그 줄만) |
| `monitor.log` | 관제 로그. 2초 간격으로 `CPU/MEM/DISK` + `PCPU/RSS/THREADS/PROCS` 기록 |
| `monitor_console.log` | 4-1 `monitor.sh`의 헬스체크 화면 출력 (`[OK]`/`[FAIL]`, 종료 코드 `exit=`) |
| `snapshots.txt` | 2초마다 `top -H`, `ps -L`(WCHAN 포함), `ps` 반복 캡처 |
| `meta.txt` | 실행 조건(`MEMORY_LIMIT` 등), 시작/종료 시각, 실행 시간, **종료 코드**, 종료 직전 `ps` |

## 실행 이름 (`runs/`)

| 이름 | 설정 (`MEMORY_LIMIT` / `CPU_MAX_OCCUPY` / `MULTI_THREAD_ENABLE`) | 결과 | 쓰인 리포트 |
|---|---|---|---|
| `oom_128` | 128 / 100 / false | 31초, 종료 코드 137 | #1 Before |
| `oom_256` | 256 / 100 / false | 39초, 137 | #1 Before |
| `oom_after` | 512 / 50 / false | 종료 없음(150초 관측) | #1 After |
| `cpu_100` | 512 / 100 / false | 41초, 143 | #2 Before |
| `cpu_50` | 512 / 50 / false | 종료 없음(120초 관측) | #2 After |
| `dl_before` | 512 / 50 / **true** | 교착, 90초 무출력 후 중단 | #3 Before |
| `dl_after` | 512 / 50 / **false** | 정상 동작(91초 관측) | #3 After, #4 보너스 |

**관측 종료 코드 143에 주의**: `oom_after`, `cpu_50`, `dl_before`, `dl_after`의 143은 앱이 아니라 측정 스크립트가 시간 초과로 종료시킨 값입니다(`meta.txt`의 `reason=`으로 구분).

## `runs_sandbox/` 에 있는 것

| 이름 | 무엇인가 |
|---|---|
| `oom_128`, `oom_128_rerun`, `oom_256`, `oom_512`, `mem_257` | 메모리·CPU 경계 조합 (VM에서는 안 돌린 조합 포함) |
| `cpu_100`, `cpu_70`, `cpu_50`, `cpu_30` | CPU 한도별 결과 |
| `dl_before`, `dl_after`, `dl_256_100_t`, `dl_512_100_t` | 교착 재현과, 멀티스레드가 켜져도 다른 장애가 먼저 나는 조합 |
| `dl_stack/` | 교착 시점 **스레드 스택 트레이스** (`gdb_threads.txt`, `kernel_stack.txt`, `futex_words.txt`, `app_excerpt.txt`) |
| `orig_check/` | 4-1 원본 `monitor.sh`를 수정 없이 앱 옆에서 실행해 본 확인 |

## `charts/`

| 파일 | 보여 주는 것 | 리포트 |
|---|---|---|
| `01_oom_rss.png` | RSS 증가 곡선, 한도별 종료 지점, After의 톱니 패턴 | #1 |
| `02_cpu_load_vs_os.png` | 앱 부하 지표 vs OS 프로세스 CPU | #2 |
| `03_deadlock.png` | 자원 대기 그래프(순환 대기) + 교착 후 CPU 0% 정체 | #3 |
| `04_scheduling.png` | A/B/C 작업의 실행 타임라인 (B→C→A) | #4 보너스 |

## `screenshots/`

| 파일 | 내용 |
|---|---|
| `01_vm_env.png` | VM 환경 (`uname -a`: Ubuntu 22.04.5, kernel 5.15) |
| `02_oom128_log.png` | 128MB 한도 종료 로그 (`Memory limit exceeded`) |
| `03_cpu100_top_1.png`, `03_cpu100_top_2.png` | CPU 장애 중 `top` (앱 부하는 오르는데 프로세스 CPU는 1% 안팎) |
| `04_dl_ps_ef.png` | 교착 중 `ps -ef`로 PID 생존 확인 |
| `05_dl_ps_L_nonowner.png` | 다른 계정에서 `ps -L`을 실행하면 WCHAN이 `-`로 보이는 모습 |
