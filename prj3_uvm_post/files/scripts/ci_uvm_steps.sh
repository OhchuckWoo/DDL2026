# ci_uvm.sh 가 source 한다. UVM 시험.
run_uvm() {  # run_uvm <test> [flash.hex] [plusargs] [log name]
  local t=$1 fl=${2:-build/uvm/flash.hex} extra=${3:-} n=${4:-$1}
  if build/uvm/soc/Vsoc_tb_top +UVM_TESTNAME=$t +BOOTROM=build/uvm/boot.hex +FLASH=$fl \
       +FRAMES=build/uvm/frames.hex +LABELS=build/uvm/labels.hex $extra > build/logs/uvm_$n.log 2>&1 \
     && grep -q "UVM_ERROR :    0" build/logs/uvm_$n.log && grep -q "UVM_FATAL :    0" build/logs/uvm_$n.log; then
    echo "PASS uvm $n: $(grep -o 'camera frames.*' build/logs/uvm_$n.log | head -1)"
    grep -o 'classes covered.*' build/logs/uvm_$n.log | head -1
    grep -o 'accepted [0-9]*, RUN .*' build/logs/uvm_$n.log | head -1
    grep -o 'POST fail at .*' build/logs/uvm_$n.log | head -1
  else
    echo "FAIL uvm $n"; grep -E "UVM_(ERROR|FATAL)|%Error|Assertion" build/logs/uvm_$n.log | head -30
    tail -n 30 build/logs/uvm_$n.log; fail=1
  fi
}
python3 verif/uvm/gen_uvm_data.py > build/logs/uvm_data.log 2>&1 || { echo "FAIL uvm data"; fail=1; }
PKG="board/pkg/soc_pkg.sv"
CPU="chip/top/top_pkg.sv chip/rtl/cpu_pkg.sv chip/pnrSrc/etri050_std.v chip/rtl/ADDER.sv chip/rtl/MUL.sv chip/rtl/ALU_CORE.sv chip/rtl/REGFILE_banked.sv chip/rtl/CPU_CONTROL.sv chip/rtl/CORE.sv chip/rtl/top_cpu_synth.sv"
BRD="board/mem/sram_async.sv board/mem/flash.sv board/mem/boot_rom.sv board/bus/shared_arb.sv board/bus/sys_bus_ctrl.sv board/periph/intc.sv board/periph/gpio.sv board/periph/video_dma.sv board/periph/cluster_ctrl.sv board/worker/worker_node.sv board/host/host_block.sv board/soc_top.sv"
SVA="verif/sva/cpu_sva.sv verif/sva/sbc_sva.sv verif/sva/intc_sva.sv verif/sva/dma_sva.sv verif/sva/cc_sva.sv verif/sva/sva_bind.sv"
if verilator -Wno-fatal -Wno-lint -Wno-style --binary --timing --assert -j "$(nproc)" --timescale 1ns/1ps \
     --top-module soc_tb_top +incdir+"$UVM_HOME" +incdir+verif/uvm +incdir+build/uvm +define+UVM_NO_DPI \
     "$UVM_HOME/uvm_pkg.sv" $PKG $CPU $BRD $SVA verif/uvm/soc_if.sv verif/uvm/soc_uvm_pkg.sv verif/uvm/soc_tb_top.sv \
     --Mdir build/uvm/soc > build/logs/uvm_build.log 2>&1; then
  echo "PASS uvm build"
  for t in soc_base_test soc_stress_test soc_run_test; do run_uvm $t; done
  run_uvm soc_timeout_test build/uvm/flash_hang.hex
  # POST 실패: Shared RAM 고장 3가지 (0x555 중간에서 / 0xAAA 마지막 주소에서 / 1 로 고정, 첫 주소)
  run_uvm soc_post_test build/uvm/flash.hex +SHARED_FAULT=2a0,004,000 soc_post_test_2a0
  run_uvm soc_post_test build/uvm/flash.hex +SHARED_FAULT=3bf,002,000 soc_post_test_3bf
  run_uvm soc_post_test build/uvm/flash.hex +SHARED_FAULT=200,800,800 soc_post_test_200
else
  echo "FAIL uvm build"; grep -E "%Error" build/logs/uvm_build.log | head -40; fail=1
fi
