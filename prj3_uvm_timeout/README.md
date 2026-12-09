# TIMEOUT UVM 시험 (soc_timeout_test)

팀 저장소 `chmpgnesupernova/1c4n-soc` 의 `main`(d10fa46) 위에 만든 변경이다.

- `soc_timeout_test.patch`: 팀 저장소에 그대로 적용할 수 있는 커밋 1개 (`git am`)
- `files/`: 바뀐 파일 7개를 팀 저장소와 같은 경로로 복사해 둔 것
- `uvm_soc_timeout_test.log`: 로컬 실행 로그 (Verilator 5.054 + uvm-2017-1.0-vlt, CI 와 같은 버전)

## 팀 저장소에 넣는 방법

팀 저장소 폴더에서 새 브랜치를 만들고 패치를 적용한다.

```bash
git checkout -b uvm-timeout origin/main
```

```bash
git am /경로/prj3_uvm_timeout/soc_timeout_test.patch
```

다른 팀원이 같은 공용 파일(`soc_if.sv`, `soc_tb_top.sv`, `soc_uvm_pkg.sv`, `ci_uvm_steps.sh`, `gen_uvm_data.py`)을
먼저 고쳤다면 충돌이 날 수 있다. 그때는 `git am --abort` 후 `files/` 의 두 새 파일을 복사하고,
공용 파일에는 아래 "공용 파일 변경" 의 줄만 손으로 추가한다.

## 바뀐 파일

| 파일 | 종류 | 내용 |
| --- | --- | --- |
| `verif/uvm/agents/cc_monitor.sv` | 새 파일 | Cluster Controller 수동 monitor. RUN 한 번마다 `cc_run_item` 방송 |
| `verif/uvm/tests/soc_timeout_test.sv` | 새 파일 | `soc_timeout_sb`(scoreboard 교체), `soc_timeout_checker`, `soc_timeout_test` |
| `verif/uvm/soc_if.sv` | 공용 | `cc_if` interface 추가 |
| `verif/uvm/soc_tb_top.sv` | 공용 | `cc_if` 연결 (CC 내부 신호, Shared RAM 의 ERR_CNT 등), config_db `cc_vif` |
| `verif/uvm/soc_uvm_pkg.sv` | 공용 | include 2줄 |
| `verif/uvm/gen_uvm_data.py` | 공용 | `flash_hang.hex` 생성 (Worker Firmware = `verif/board/fw/cc_hang.s`) |
| `scripts/ci_uvm_steps.sh` | 공용 | `run_uvm <test> [flash.hex]`, `soc_timeout_test` 실행 추가 |

`soc_scoreboard.sv` 는 고치지 않았다. 이 시험에서만 factory override 로 `soc_timeout_sb` 를 끼운다.

## 확인하는 것

1. RUN 은 정확히 `CC_TIMEOUT`(65,536)클럭 뒤에 끝나고, 그 클럭에 TIMEOUT 비트와 CLUSTER 이벤트
2. Host 가 TIMEOUT 비트를 2,000클럭 안에 지움 (실제 34클럭)
3. GATHER 쓰기, DONE, GPIO 결과 없음
4. 받아들인 프레임마다 TIMEOUT 1번, `ERR_CNT`(0x2EA) = TIMEOUT 횟수, `DROP_CNT` = 0
5. TIMEOUT 뒤에도 다음 프레임 처리 (3장 모두), 끝나면 `SLOT0_ST` = 0, `CL_BUSY` = 0

## 결과

```
PASS uvm soc_base_test: camera frames 8, accepted 8, outputs 8, matched 8, errors 0
PASS uvm soc_stress_test: camera frames 20, accepted 8, outputs 8, matched 8, errors 0
PASS uvm soc_run_test: camera frames 6, accepted 3, outputs 3, matched 3, errors 0
PASS uvm soc_timeout_test: camera frames 3, accepted 3, outputs 0 (expected 0: every frame times out)
accepted 3, RUN 3, TIMEOUT 3, ERR_CNT 3, DROP_CNT 0, GATHER writes 0, DONE 0
```

일부러 넣은 버그(검증 후 되돌림)와 시험이 낸 오류:

| 버그 | 잡은 오류 |
| --- | --- |
| `cluster_ctrl.sv` TIMEOUT 1클럭 일찍 | `RUN lasted 65535 clocks, expected CC_TIMEOUT = 65536` ×3 |
| TIMEOUT 뒤 GATHER 로 감 | partial-result writes 255, DONE 3, GPIO outputs 3 |
| TIMEOUT 때 CLUSTER 이벤트 없음 | TIMEOUT never cleared, DROP_CNT 2, Host not idle |
| `host_fw.s` ERR_CNT 증가 안 함 | `ERR_CNT = 0, expected 3` |
| 정상 Worker Firmware 로 실행 | RUN ended without TIMEOUT ×3 (정상 계산은 약 32,400클럭) |
