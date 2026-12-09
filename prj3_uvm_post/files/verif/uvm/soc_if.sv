interface cam_if (input logic clk);
    logic       vsync = 0, valid = 0;
    logic [7:0] data  = '0;
endinterface

interface gpio_if (input logic clk);
    logic [11:0] out;
    logic [11:0] in = 12'h001;
endinterface

interface bus_if (input logic clk);
    logic       dma_wr;
    logic [9:0] dma_addr;
    logic [11:0] dma_data;
    logic       dma_done;
    logic       rst_n;
endinterface

interface cc_if (input logic clk);
    logic        rst_n;
    logic        wrst_n;              // 1 = RUN
    logic        timeout_bit, done_bit; // CC_STAT.TIMEOUT, CC_STAT.DONE
    logic        evt_cluster;         // CLUSTER interrupt event
    logic        gather_we;           // GATHER
    logic [11:0] err_cnt, drop_cnt;   // Host Firmware : ERR_CNT, DROP_CNT (Shared RAM)
    logic [11:0] slot_st, cl_busy;    // SLOT0_ST, CL_BUSY
endinterface

interface host_if (input logic clk);
    logic        rst_n;
    logic [9:0]  addr;                // Host CPU address
    logic        we;
    logic [11:0] wdata, rdata;        // rdata: Shared RAM fault applied
    logic        boot;                // BOOT_CTRL.BOOT
endinterface
