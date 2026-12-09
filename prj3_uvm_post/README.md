# POST 실패 UVM 시험 (soc_post_test)

팀 저장소 `chmpgnesupernova/1c4n-soc` 의 `main`(d10fa46) 위에 TIMEOUT 시험(`../prj3_uvm_timeout`)을 넣은 상태에서 만든 변경이다.
**TIMEOUT 패치를 먼저 적용해야 한다.** `run_uvm` 함수와 `soc_if.sv`, `soc_tb_top.sv` 의 TIMEOUT 쪽 줄 위에 덧붙였기 때문이다.

- `soc_post_test.patch`: 팀 저장소에 그대로 적용할 수 있는 커밋 1개 (`git am`)
- `files/`: 바뀐 파일 6개를 팀 저장소와 같은 경로로 복사해 둔 것 (TIMEOUT 변경이 들어 있는 최종 상태)
- `logs/uvm_soc_post_test_*.log`: 정상 실행 로그 3개 (Verilator 5.054 + uvm-2017-1.0-vlt, CI 와 같은 버전)
- `logs/mut_post_*.log`: 부트로더에 버그를 넣고 돌린 로그 15개 (아래 표)

## POST 가 하는 일 (`sw/boot/bootloader.s`)

전원을 켜면 Host 가 Boot ROM 의 부트로더부터 실행한다. 첫 단계가 POST(Power-On Self-Test)다.

1. Shared RAM `0x200~0x3BF`(448워드)에 `0x555` 를 모두 쓰고, 처음부터 다시 읽어 비교
2. 같은 일을 `0xAAA` 로 한 번 더 (`0x555` 와 `0xAAA` 는 비트가 서로 반대라 모든 비트가 0 과 1 을 한 번씩 겪는다)
3. 하나라도 다르면 `GPIO_OUT = 0xFFF` 를 쓰고 HALT. 다 맞으면 Flash 복사, Host Firmware 로 넘어감

고장은 `board/mem/sram_async.sv` 의 `+SHARED_FAULT=<주소>,<마스크>,<값>` 으로 넣는다. 그 주소를 읽을 때 마스크 비트를 값으로 바꿔 준다.

## 팀 저장소에 넣는 방법

팀 저장소 폴더에서 (TIMEOUT 패치를 적용한 브랜치에서) 패치를 적용한다.

```bash
git am /경로/prj3_uvm_timeout/soc_timeout_test.patch
```

```bash
git am /경로/prj3_uvm_post/soc_post_test.patch
```

## 바뀐 파일

| 파일 | 종류 | 내용 |
| --- | --- | --- |
| `verif/uvm/agents/host_monitor.sv` | 새 파일 | Host CPU 버스 수동 monitor. 0x200 이상 접근 하나마다 `host_acc`(주소, 읽기/쓰기, 값) 방송 |
| `verif/uvm/tests/soc_post_test.sv` | 새 파일 | `soc_post_sb`(scoreboard 교체), `soc_post_checker`(기준 모델 + 비교), `soc_post_test` |
| `verif/uvm/soc_if.sv` | 공용 | `host_if` interface 추가 |
| `verif/uvm/soc_tb_top.sv` | 공용 | `host_if` 연결 (`h_addr`, `h_we`, `h_wdata`, `h_rdata`, `boot`), config_db `host_vif` |
| `verif/uvm/soc_uvm_pkg.sv` | 공용 | include 2줄 |
| `scripts/ci_uvm_steps.sh` | 공용 | `run_uvm <test> [flash.hex] [plusargs] [로그 이름]`, POST 시험 3번 실행 |

`soc_scoreboard.sv` 는 고치지 않았다. factory override 로 `soc_post_sb` 를 끼우고, 예상표에 `0xFFF`(frame_id 255, class 15) 하나만 넣어 둔다.

## 구조

```
host_if ──> host_monitor ──(host_acc)──> soc_post_checker
                                          ├ 기준 모델: +SHARED_FAULT 로 POST 접근 순서를 미리 계산
                                          └ 실제 접근을 하나씩 비교, 다 끝난 뒤 접근이 있으면 오류 (HALT 안 함)
gpio_monitor ──(gpio_item)──> soc_post_sb : GPIO 출력이 0xFFF 하나, 받아들인 프레임 0
soc_post_test.check_phase : BOOT = 1, 마지막 GPIO_OUT = 0xFFF, Worker 실행 0번
```

Host CPU 의 SW 는 2클럭이다 (첫 클럭 주소만, 둘째 클럭 `we = 1`). 그래서 monitor 는 주소가 같은 클럭들을 접근 하나로 묶는다.

## 확인하는 것

1. 쓴 주소와 값, 읽은 주소와 값이 기준 모델과 하나하나 같음 (어느 패턴의 어느 주소에서 멈추는지 포함)
2. 마지막 접근이 `GPIO_OUT(0x3F8) <- 0xFFF`, 그 뒤 Host 버스 접근 없음 (HALT)
3. `BOOT` 가 1 그대로 (Host Firmware 로 넘어가지 않음)
4. GPIO 출력은 `0xFFF` 한 번, 끝까지 유지
5. 카메라 프레임 3장이 와도 받아들이지 않음, Worker 실행 없음

## 고장 3가지 (CI 에서 모두 실행)

| 로그 이름 | `+SHARED_FAULT` | 뜻 | 멈추는 곳 |
| --- | --- | --- | --- |
| `soc_post_test_2a0` | `2a0,004,000` | 0x2A0 의 bit2 가 0 으로 고정 | `0x555` 읽기 161번째 (0x2A0) |
| `soc_post_test_3bf` | `3bf,002,000` | 0x3BF 의 bit1 이 0 으로 고정 | `0x555` 통과, `0xAAA` 의 마지막 주소 |
| `soc_post_test_200` | `200,800,800` | 0x200 의 bit11 이 1 로 고정 | `0x555` 읽기 첫 번째 |

`0x2A0` 은 보드 시험(`verif/soc/scenarios.py` 의 `post`)과 같은 고장이다.

## 결과

```
PASS uvm soc_base_test: camera frames 8, accepted 8, outputs 8, matched 8, errors 0
PASS uvm soc_stress_test: camera frames 20, accepted 8, outputs 8, matched 8, errors 0
PASS uvm soc_run_test: camera frames 6, accepted 3, outputs 3, matched 3, errors 0
PASS uvm soc_timeout_test: camera frames 3, accepted 3, outputs 0 (expected 0: every frame times out)
PASS uvm soc_post_test_2a0: camera frames 3, accepted 0, outputs 1, matched 0xFFF 1 (expected: one 0xFFF, no frame accepted)
POST fail at pattern 555 address 2a0 (read 551) as predicted: clock 4613, matched 610/610 accesses (0x555 W448 R161, 0xAAA W0 R0), after 0, BOOT 1, GPIO_OUT fff, worker runs 0
PASS uvm soc_post_test_3bf: camera frames 3, accepted 0, outputs 1, matched 0xFFF 1 (expected: one 0xFFF, no frame accepted)
POST fail at pattern aaa address 3bf (read aa8) as predicted: clock 14386, matched 1793/1793 accesses (0x555 W448 R448, 0xAAA W448 R448), after 0, BOOT 1, GPIO_OUT fff, worker runs 0
PASS uvm soc_post_test_200: camera frames 3, accepted 0, outputs 1, matched 0xFFF 1 (expected: one 0xFFF, no frame accepted)
POST fail at pattern 555 address 200 (read d55) as predicted: clock 3173, matched 450/450 accesses (0x555 W448 R1, 0xAAA W0 R0), after 0, BOOT 1, GPIO_OUT fff, worker runs 0
```

## 일부러 넣은 버그 (`sw/boot/bootloader.s`, 검증 후 되돌림)

강의 lec5 의 `+INJECT_BUG` 와 같은 방식이다. 버그가 있으면 시험이 FAIL 을 내야 시험이 쓸모 있다.

| 버그 | 0x2A0 | 0x3BF | 0x200 | 잡은 오류 (예) |
| --- | --- | --- | --- | --- |
| `no_compare`: 읽은 값 비교 결과를 무시 | FAIL | FAIL | FAIL | GPIO outputs 0, Host bus accesses after POST failure, frames accepted |
| `no_halt`: 0xFFF 를 쓰고 멈추지 않고 부팅 계속 | FAIL | FAIL | FAIL | `BOOT = 0`, Host bus access after POST failure: read 3c8 |
| `wrong_code`: 0xFFF 대신 0xFFE 출력 | FAIL | FAIL | FAIL | `GPIO_OUT = ffe`, access differs from the model |
| `skip_aaa`: 0xAAA 패턴 생략 | PASS | FAIL | PASS | 0 GPIO outputs, `BOOT = 0` |
| `short_read`: 마지막 주소(0x3BF)를 읽지 않음 | PASS | FAIL | PASS | 0 GPIO outputs, accesses differ from the model |

`skip_aaa`, `short_read` 는 `0x3BF` 고장에서만 잡힌다. 그래서 고장을 한 가지만 넣지 않고 3가지를 돌린다.
