#!/usr/bin/env bash
# TIMEOUT / POST 시험에 일부러 버그를 넣어 UVM 이 잡아내는지 확인한다.
# 팀 저장소 맨 위 폴더(1C4N-SoC)에서 실행:  bash bug_check.sh
#   - soc_timeout_test, soc_post_test 패치가 먼저 적용되어 있어야 한다.
#   - 원본 파일은 build/bug_bak 에 복사해 두고, 끝나면(중간에 멈춰도) 자동으로 되돌린다.
#   - 파형: build/wave/<이름>.fst (GTKWave 로 연다). 파형 없이 하려면 TRACE= bash bug_check.sh
#   - FST 빌드가 lz4.h 때문에 실패하면 VCD 로:  TRACE=--trace bash bug_check.sh
set -u
# UVM 위치: UVM_HOME 이 비었거나 uvm_pkg.sv 가 없으면 학교 서버 경로에서 찾는다
if [ ! -f "${UVM_HOME:-}/uvm_pkg.sv" ]; then
  for d in /usr/local/include/uvm/*/src /usr/local/include/uvm/src /usr/local/include/uvm; do
    [ -f "$d/uvm_pkg.sv" ] && { UVM_HOME=$d; break; }
  done
fi
[ -f "${UVM_HOME:-}/uvm_pkg.sv" ] || { echo "uvm_pkg.sv 를 못 찾음. export UVM_HOME=<uvm_pkg.sv 가 있는 폴더> 후 다시 실행"; exit 1; }
echo "UVM_HOME=$UVM_HOME"
TRACE=${TRACE---trace-fst}
EXT=fst; [ "$TRACE" = "--trace" ] && EXT=vcd
L=build/logs/bug; W=build/wave; K=build/bug_bak
mkdir -p $L $W $K
EDIT="board/periph/cluster_ctrl.sv sw/host/host_fw.s sw/boot/bootloader.s"
for f in $EDIT; do cp "$f" $K/; done
restore() {
  for f in $EDIT; do cp "$K/$(basename "$f")" "$f"; done
  python3 verif/uvm/gen_uvm_data.py > $L/data.log 2>&1
  echo "원본 파일 복구 완료"
}
trap restore EXIT

PKG="board/pkg/soc_pkg.sv"
CPU="chip/top/top_pkg.sv chip/rtl/cpu_pkg.sv chip/pnrSrc/etri050_std.v chip/rtl/ADDER.sv chip/rtl/MUL.sv chip/rtl/ALU_CORE.sv chip/rtl/REGFILE_banked.sv chip/rtl/CPU_CONTROL.sv chip/rtl/CORE.sv chip/rtl/top_cpu_synth.sv"
BRD="board/mem/sram_async.sv board/mem/flash.sv board/mem/boot_rom.sv board/bus/shared_arb.sv board/bus/sys_bus_ctrl.sv board/periph/intc.sv board/periph/gpio.sv board/periph/video_dma.sv board/periph/cluster_ctrl.sv board/worker/worker_node.sv board/host/host_block.sv board/soc_top.sv"
SVA="verif/sva/cpu_sva.sv verif/sva/sbc_sva.sv verif/sva/intc_sva.sv verif/sva/dma_sva.sv verif/sva/cc_sva.sv verif/sva/sva_bind.sv"
WAVE_SV=$(dirname "$0")/soc_wave.sv; [ -n "$TRACE" ] || WAVE_SV=

build() {  # build <폴더>
  echo "빌드 $1 ..."
  verilator -Wno-fatal -Wno-lint -Wno-style --binary --timing --assert $TRACE -j 0 --timescale 1ns/1ps \
    --top-module soc_tb_top +incdir+"$UVM_HOME" +incdir+verif/uvm +incdir+build/uvm +define+UVM_NO_DPI \
    "$UVM_HOME/uvm_pkg.sv" $PKG $CPU $BRD $SVA verif/uvm/soc_if.sv verif/uvm/soc_uvm_pkg.sv verif/uvm/soc_tb_top.sv \
    $WAVE_SV --Mdir "$1" > $L/build_$(basename "$1").log 2>&1 \
    || { echo "빌드 실패: $L/build_$(basename "$1").log"; grep -E '%Error|error' $L/build_$(basename "$1").log | head; exit 1; }
}

run() {  # run <이름> <정상이면 pass, 버그면 bug> <실행파일> <시험> <flash> [plusargs]
  local n=$1 want=$2 x=$3 t=$4 fl=$5 extra=${6:-}
  $x +UVM_TESTNAME=$t +BOOTROM=build/uvm/boot.hex +FLASH=$fl +FRAMES=build/uvm/frames.hex \
     +LABELS=build/uvm/labels.hex +WAVE=$W/$n.$EXT $extra > $L/$n.log 2>&1
  local e f
  e=$(grep -o 'UVM_ERROR : *[0-9]*' $L/$n.log | grep -o '[0-9]*$'); e=${e:-?}
  f=$(grep -o 'UVM_FATAL : *[0-9]*' $L/$n.log | grep -o '[0-9]*$'); f=${f:-?}
  if [ "$e" = 0 ] && [ "$f" = 0 ]; then
    [ $want = pass ] && echo "PASS    $n" || echo "놓침!   $n  (버그인데 UVM_ERROR 0)"
  else
    [ $want = bug ] && echo "잡음    $n  (UVM_ERROR $e, UVM_FATAL $f)" || echo "FAIL!   $n  (정상인데 UVM_ERROR $e)"
    grep -E '^UVM_(ERROR|FATAL) [^:]' $L/$n.log | head -3 | sed 's/^/          /'
  fi
}

data() { python3 verif/uvm/gen_uvm_data.py > $L/data.log 2>&1 || { echo "어셈블 실패: $L/data.log"; exit 1; }; }
# 버그가 실제로 들어갔는지(파일이 바뀌었는지) 확인. 안 바뀌었으면 시험하지 않고 알린다
chk() { cmp -s "$1" "$K/$(basename "$1")" && { echo "삽입실패 $1 을 고치지 못함 (코드 모양이 다름). 이 버그는 건너뜀"; return 1; }; return 0; }
back() { cp "$K/$(basename "$1")" "$1"; }

X=build/uvm/bug/Vsoc_tb_top
data
build build/uvm/bug
echo "== 정상 (모두 PASS 여야 한다)"
run ok_timeout  pass $X soc_timeout_test build/uvm/flash_hang.hex
run ok_post_2a0 pass $X soc_post_test    build/uvm/flash.hex +SHARED_FAULT=2a0,004,000

echo "== TIMEOUT 버그"
# T1: Worker 가 멈추지 않는 정상 펌웨어로 실행 -> TIMEOUT 이 안 생긴다
run bugT1_no_hang bug $X soc_timeout_test build/uvm/flash.hex
# T2: Host 펌웨어가 TIMEOUT 때 ERR_CNT 를 올리지 않는다
sed -i -E '/^HC_TIMEOUT:/,/^HC_END:/{/^ +ADDI [a-z0-9]+, 1( |$)/d}' sw/host/host_fw.s
chk sw/host/host_fw.s && data && run bugT2_no_errcnt bug $X soc_timeout_test build/uvm/flash_hang.hex
back sw/host/host_fw.s; data

echo "== POST 버그 (부트로더)"
# P1: 실패 코드를 0xFFF 대신 0xFFE 로 낸다
sed -i -E '/^POST_FAIL:/,/HALT/{/^ +SUB [a-z0-9]+, m2( |$)/{p}}' sw/boot/bootloader.s
chk sw/boot/bootloader.s && data && run bugP1_wrong_code bug $X soc_post_test build/uvm/flash.hex +SHARED_FAULT=2a0,004,000
back sw/boot/bootloader.s
# P2: 실패해도 멈추지(HALT) 않고 부팅을 계속한다
sed -i '/^POST_FAIL:/,/HALT/{s|^    HALT|    LIM COPY_HOST/4\n    BNEZ addr, addr|}' sw/boot/bootloader.s
chk sw/boot/bootloader.s && data && run bugP2_no_halt bug $X soc_post_test build/uvm/flash.hex +SHARED_FAULT=2a0,004,000
back sw/boot/bootloader.s
# P3: 읽은 값을 비교하지 않는다 (고장을 못 본다)
sed -i '/^POST_R:/,/BNEZ ra, ra/{/BNEZ m1, addr/d}' sw/boot/bootloader.s
chk sw/boot/bootloader.s && data && run bugP3_no_compare bug $X soc_post_test build/uvm/flash.hex +SHARED_FAULT=2a0,004,000
back sw/boot/bootloader.s; data

echo "== TIMEOUT 버그 (회로, 다시 빌드)"
# T3: Cluster Controller 가 1 클럭 일찍 TIMEOUT 을 낸다 (65536 -> 65535)
sed -i 's/(CC_TIMEOUT - 1)/(CC_TIMEOUT - 2)/' board/periph/cluster_ctrl.sv
chk board/periph/cluster_ctrl.sv && build build/uvm/bug_rtl && run bugT3_early_timeout bug build/uvm/bug_rtl/Vsoc_tb_top soc_timeout_test build/uvm/flash_hang.hex
echo "로그: $L/   파형: $W/"
