# 파형 보기 + 버그 주입 확인 (TIMEOUT, POST)

새 main(be32447, dev_banked 병합)에서 확인했다.

## 0. 새 main 에서 RTL 이 바뀌었나?

| 구분 | 이전 main 대비 변경 | 내 시험에 영향 |
|---|---|---|
| CPU (chip/rtl) | `REGFILE_banked.sv` 하나 (레지스터 12개) | 없음 |
| 보드 (board/: cluster_ctrl, sram_async, 버스 등) | 없음 | 없음 |
| 펌웨어 (sw/) | 레지스터 이름만 바뀜 (m5, m7 등) | 없음 |
| 합성용 dev_banked 와 main | 코드 동일 | - |

→ 회로나 시험 코드를 고칠 필요 없음. main 에는 아직 내 TIMEOUT/POST 시험이 없으니 패치를 먼저 적용한다 (내 저장소를 ~/DDL2026 에 받아 두었다고 가정).

```
git am ~/DDL2026/prj3_uvm_timeout/soc_timeout_test.patch ~/DDL2026/prj3_uvm_post/soc_post_test.patch
```

## 1. 파일

| 파일 | 하는 일 |
|---|---|
| `soc_wave.sv` | 파형 저장. 빌드 명령 끝에 이 파일과 `--trace-fst` 를 더하면 `soc_tb_top` 안에 저절로 들어간다(bind). 팀 파일은 안 건드린다 |
| `bug_check.sh` | 정상 2개 + 버그 6개를 차례로 넣고 빌드, 실행, 결과 출력. 끝나면 원본 파일 자동 복구 |
| `timeout.gtkw`, `post.gtkw` | GTKWave 에 볼 신호 목록 |
| `logs/`, `img/` | 내가 돌린 결과 |

## 2. 실행 (학교 서버, 팀 저장소 맨 위 폴더에서)

```
export UVM_HOME=/usr/local/include/uvm/1800.2-2020.3.1/src
bash ~/DDL2026/prj3_uvm_wave_bug/bug_check.sh
```

FST 빌드가 `lz4.h` 없음으로 실패하면 VCD 로: `TRACE=--trace bash .../bug_check.sh`

파형 열기:

```
gtkwave build/wave/ok_timeout.fst ~/DDL2026/prj3_uvm_wave_bug/timeout.gtkw
gtkwave build/wave/ok_post_2a0.fst ~/DDL2026/prj3_uvm_wave_bug/post.gtkw
```

시험 하나만 파형과 함께 돌리려면 실행 명령에 `+WAVE=build/wave/이름.fst` 를 붙인다
(`+WAVE_START=클럭`, `+WAVE_STOP=클럭` 으로 구간 제한 가능).

## 3. 결과 (전부 잡힘)

| 이름 | 넣은 버그 | 고친 곳 | UVM 메시지 |
|---|---|---|---|
| ok_timeout | 없음 | - | PASS |
| ok_post_2a0 | 없음 (RAM 0x2A0 고장) | - | PASS |
| T1 no_hang | 멈추지 않는 정상 Worker 로 실행 | `+FLASH=flash.hex` | `RUN ended without TIMEOUT` ×3 |
| T2 no_errcnt | TIMEOUT 때 ERR_CNT++ 안 함 | `host_fw.s` HC_TIMEOUT 의 `ADDI m7, 1` 삭제 | `ERR_CNT = 0, expected 3` |
| T3 early_timeout | 1 클럭 일찍 TIMEOUT | `cluster_ctrl.sv` `CC_TIMEOUT - 1` → `- 2` (재빌드) | `RUN lasted 65535 clocks` ×3 |
| P1 wrong_code | 실패 코드 0xFFE | `bootloader.s` POST_FAIL 의 `SUB m5, m2` 두 번 | `got write 3f8 <- ffe, expected fff` |
| P2 no_halt | 실패 후 HALT 안 하고 부팅 계속 | `bootloader.s` POST_FAIL 의 `HALT` → 부팅으로 점프 | `Host bus access after POST failure (should HALT)` |
| P3 no_compare | 읽은 값 비교 안 함 | `bootloader.s` POST_R 의 `BNEZ m1, addr` 삭제 | `got read 2a1, expected write 3f8 <- fff` |

## 4. 파형에서 볼 것

TIMEOUT (`state` 011 = RUN, `timer` 십진수)

| 정상 | T1: TIMEOUT 없음 | T2: ERR_CNT 안 올라감 |
|---|---|---|
| RUN 3번 모두 timer 65536 에서 끝, timeout_bit 1, err_cnt 1→2→3 | RUN 이 약 29700 클럭에 끝, timeout_bit 0 | timeout 은 3번 났는데 err_cnt 0 그대로 |

![정상](img/ok_timeout.png)
![T1](img/bugT1_no_hang.png)
![T2](img/bugT2_no_errcnt.png)

POST (`out` = GPIO_OUT)

| 정상 | P2: HALT 안 함 |
|---|---|
| out = FFF 뒤 addr 멈춤, boot 1 유지, wrst_n 0 | boot 0 으로 내려가고 Host 가 계속 돌며 Worker 리셋(wrst_n)까지 풀림 |

![정상](img/ok_post_2a0.png)
![P2](img/bugP2_no_halt.png)
