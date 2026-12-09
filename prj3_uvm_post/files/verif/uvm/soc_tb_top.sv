// UVM top: soc_top 과 인터페이스 연결, 데이터 로드, run_test
//   +BOOTROM +FLASH (메모리 모델, TIMEOUT 시험은 flash_hang.hex), +FRAMES=<frames.hex> +LABELS=<labels.hex>, +UVM_TESTNAME
//   +SHARED_FAULT=<addr>,<mask>,<value> (POST 시험: Shared RAM 고장 주입, board/mem/sram_async.sv)
`timescale 1ns/1ps
module soc_tb_top;
    import uvm_pkg::*;
    import soc_uvm_pkg::*;
    logic clk = 0, rst_n = 0;
    always #32.5 clk = ~clk;

    cam_if  cam  (clk);
    gpio_if gpio (clk);
    bus_if  bus  (clk);
    cc_if   cc   (clk);
    host_if host (clk);

    soc_top dut (
        .clk, .rst_n,
        .cam_vsync(cam.vsync), .cam_valid(cam.valid), .cam_data(cam.data),
        .gpio_out(gpio.out), .gpio_in(gpio.in)
    );

    assign bus.dma_wr   = dut.u_sbc.dma_gnt;
    assign bus.dma_addr = dut.u_sbc.dma_addr;
    assign bus.dma_data = dut.u_sbc.dma_wdata;
    assign bus.dma_done = dut.u_dma.evt_dma;
    assign bus.rst_n    = rst_n;

    // Cluster Controller 내부 신호와 Host 시스템 변수 (주소는 sw/host/host_fw.s 의 .EQU)
    assign cc.rst_n       = rst_n;
    assign cc.wrst_n      = dut.u_cc.wrst_n;
    assign cc.timeout_bit = dut.u_cc.timeout_bit;
    assign cc.done_bit    = dut.u_cc.done_bit;
    assign cc.evt_cluster = dut.u_cc.evt_cluster;
    assign cc.gather_we   = dut.u_cc.m_req && dut.u_cc.m_we;
    assign cc.slot_st     = dut.u_shared.mem[10'h2E0];   // SLOT0_ST
    assign cc.cl_busy     = dut.u_shared.mem[10'h2E4];   // CL_BUSY
    assign cc.drop_cnt    = dut.u_shared.mem[10'h2E9];   // DROP_CNT
    assign cc.err_cnt     = dut.u_shared.mem[10'h2EA];   // ERR_CNT

    // Host CPU 버스 (POST 시험)
    assign host.rst_n = rst_n;
    assign host.addr  = dut.h_addr;
    assign host.we    = dut.h_we;
    assign host.wdata = dut.h_wdata;
    assign host.rdata = dut.h_rdata;
    assign host.boot  = dut.boot;

    initial begin
        string f;
        bit [7:0] fr [N_IMG_DATA * 128];
        int lb [N_IMG_DATA];
        if ($value$plusargs("FRAMES=%s", f)) $readmemh(f, g_frames);
        if ($value$plusargs("LABELS=%s", f)) $readmemh(f, g_labels);
        uvm_config_db #(virtual cam_if)::set(null, "*", "cam_vif", cam);
        uvm_config_db #(virtual gpio_if)::set(null, "*", "gpio_vif", gpio);
        uvm_config_db #(virtual bus_if)::set(null, "*", "bus_vif", bus);
        uvm_config_db #(virtual cc_if)::set(null, "*", "cc_vif", cc);
        uvm_config_db #(virtual host_if)::set(null, "*", "host_vif", host);
        repeat (4) @(negedge clk);
        rst_n = 1;
    end
    initial run_test();
endmodule
